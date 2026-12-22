//+------------------------------------------------------------------+
//|                                           H1EaResultRecorder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_ANALYSIS_RESULTRECORDER_MQH
#define MSTNGH1EA_ANALYSIS_RESULTRECORDER_MQH

#include <MstngH1Ea\Analysis\H1EaAccountSampler.mqh>
#include <MstngH1Ea\Analysis\H1EaPositionIdentity.mqh>
#include <MstngH1Ea\Analysis\H1EaResultDealWriter.mqh>
#include <MstngH1Ea\Analysis\H1EaResultStatistics.mqh>
#include <MstngH1Ea\Runtime\H1EaTextUtil.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaRunEntity.mqh>
#include <Mstng\Database\H1EaDatabaseContext.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * TESTERの28 Runを一つの結果として記録する。売買・判定・CSVには関与しない。
 * 専用接続はロック待機を行わず、欠落が一度でも生じた結果を完了扱いにしない。
 */
class H1EaResultRecorder {
public:
    /**
     * DBへ接続せず未使用状態にする。
     */
    H1EaResultRecorder() {
        this.active = false;
        this.sessionInserted = false;
        this.failed = false;
        this.onTesterReached = false;
        this.statisticsAvailable = false;
        this.dealsComplete = false;
        this.sequence = 0;
        this.lastObservedTime = 0;
        this.lastSavedTime = 0;
        this.nextFailureRetryTime = 0;
        this.errorText = "";
        this.positionState = "";

        this.logger.setSymbolNameAndTimeFrame(_Symbol, PERIOD_H1);
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 自分の接続だけを閉じる。終端状態は明示的なclose()で確定する。
     */
    ~H1EaResultRecorder() {
        this.database.close();
    }

    /**
     * CSV設定と独立して、同じsessionの28 Runだけを記録対象にする。
     * DB障害はログと結果状態へ残し、EAの開始・売買を停止しない。
     */
    void initialize(const H1EaRunEntity &fromRuns[], const datetime fromTradeStart) {
        if (!Util::isStrategyTester() || MQLInfoInteger(MQL_OPTIMIZATION) || this.active) {
            return;
        }

        if (ArraySize(fromRuns) != 28 || !H1EaSql::isHash(fromRuns[0].sessionUid)) {
            this.fail("RESULT_RUNS_INVALID");
            return;
        }

        this.sessionUid = fromRuns[0].sessionUid;
        this.programVersion = fromRuns[0].programVersion;
        this.runIds = "";
        for (int i = 0; i < 28; i++) {
            if (fromRuns[i].id <= 0 || fromRuns[i].sourceMode != "TESTER"
                    || fromRuns[i].sessionUid != this.sessionUid || fromRuns[i].symbolName == ""
                    || fromRuns[i].programVersion != this.programVersion
                    || H1EaTextUtil::parseTicket(fromRuns[i].magicNumber) == 0) {
                this.fail("RESULT_RUN_SCOPE_INVALID");
                return;
            }

            for (int j = 0; j < i; j++) {
                if (fromRuns[j].id == fromRuns[i].id || fromRuns[j].symbolName == fromRuns[i].symbolName) {
                    this.fail("RESULT_RUN_DUPLICATE");
                    return;
                }
            }

            this.identity.set(i, fromRuns[i].symbolName, H1EaTextUtil::parseTicket(fromRuns[i].magicNumber));
            if (i > 0) {
                this.runIds += ",";
            }
            this.runIds += IntegerToString(fromRuns[i].id);
        }

        this.tradeStart = fromTradeStart;
        this.startedTime = TimeCurrent();
        ResetLastError();
        this.initialBalance = AccountInfoDouble(ACCOUNT_BALANCE);
        this.accountCurrency = AccountInfoString(ACCOUNT_CURRENCY);
        this.accountServer = AccountInfoString(ACCOUNT_SERVER);
        this.leverage = AccountInfoInteger(ACCOUNT_LEVERAGE);
        if (GetLastError() != 0 || !H1EaAccountSampler::isMeasurementValid(this.initialBalance)
                || this.accountCurrency == "" || this.accountServer == "" || this.leverage <= 0) {
            // 必須の口座情報を取得できない場合は、0や空文字でsessionを作らない。
            this.fail("RESULT_ACCOUNT_INVALID");
            return;
        }

        this.active = true;
        if (!this.ensureSession()) {
            this.fail("RESULT_SESSION_OPEN_FAILED");
            return;
        }

        this.logger.info(__FUNCTION__, "RESULT_RECORDING session=" + this.sessionUid + " interval=60");
        this.sample();
    }

    /**
     * 売買処理後に観測する。通常は秒内の重複読取を避け、約定通知時だけ再確認する。
     * 売買開始後の初回、保有数量・ID変更、1分間隔、および終了時に保存する。
     */
    void sample(const bool fromTradeEvent = false, const bool fromEnd = false) {
        if (!this.active || this.onTesterReached) {
            return;
        }

        datetime now = TimeCurrent();
        if (this.failed) {
            this.retryFailureState(now, fromEnd);
            return;
        }

        if (now < this.tradeStart || (!fromTradeEvent && !fromEnd && now <= this.lastObservedTime)) {
            return;
        }

        this.lastObservedTime = now;
        H1EaAccountSampler account;
        string failure = account.collect(this.identity);
        if (failure != "") {
            this.fail(failure);
            return;
        }

        string reason = "INTERVAL";
        if (this.sequence == 0) {
            reason = "START";
        } else if (account.state != this.positionState) {
            reason = "POSITION_CHANGE";
        } else if (!fromEnd && now < this.lastSavedTime + 60) {
            return;
        }

        if (fromEnd) {
            reason = "END";
        }

        string sql = "INSERT INTO h1_ea_account_samples(session_uid,sequence,server_time,reason,"
            + "balance,equity,margin,free_margin,margin_level,open_profit,positions,pending_orders,foreign_positions,foreign_orders) VALUES("
            + H1EaSql::text(this.sessionUid) + "," + IntegerToString(this.sequence + 1) + ","
            + IntegerToString(now) + "," + H1EaSql::text(reason) + ","
            + H1EaSql::real(account.balance) + "," + H1EaSql::real(account.equity) + "," + H1EaSql::real(account.margin) + ","
            + H1EaSql::real(account.freeMargin) + "," + H1EaSql::real(account.marginLevel) + "," + H1EaSql::real(account.openProfit) + ","
            + IntegerToString(account.positions) + "," + IntegerToString(account.pendingOrders) + ","
            + IntegerToString(account.foreignPositions) + "," + IntegerToString(account.foreignOrders) + ")";
        if (!H1EaSql::execute(this.database.getHandle(), sql)) {
            this.fail("RESULT_SAMPLE_SAVE_FAILED");
            return;
        }

        this.sequence++;
        this.lastSavedTime = now;
        this.positionState = account.state;
    }

    /**
     * OnTester到達の事実、標準統計と対象EAの全約定を保存する。
     * 指定した予定期間の完走を意味せず、ここではRECORDEDへ変更しない。
     */
    void finish() {
        if (!this.active || this.onTesterReached || !Util::isStrategyTester()) {
            return;
        }

        this.sample(true, true);
        this.onTesterReached = true;
        if (!this.ensureSession()) {
            this.fail("RESULT_FINISH_SESSION_UNAVAILABLE");
            return;
        }

        string failure = H1EaResultStatistics::saveStatistics(this.database.getHandle(), this.sessionUid);
        if (failure != "") {
            this.fail(failure);
        } else {
            this.statisticsAvailable = true;
        }

        failure = H1EaResultDealWriter::saveDeals(this.database.getHandle(), this.sessionUid, this.identity);
        if (failure != "") {
            this.fail(failure);
        } else {
            this.dealsComplete = true;
        }
    }

    /**
     * 子Controller.shutdown後に監査を読み直し、記録完了・中断・失敗を確定する。
     */
    void close(const int fromReason) {
        if (!this.active) {
            this.database.close();
            return;
        }

        if (!this.onTesterReached) {
            this.sample(true, true);
        }
        if (!this.ensureSession()) {
            this.fail("RESULT_CLOSE_SESSION_UNAVAILABLE");
            this.database.close();
            this.active = false;
            return;
        }

        string state = "INTERRUPTED";
        if (fromReason == REASON_INITFAILED) {
            this.fail("RESULT_INITIALIZATION_FAILED");
        }
        if (!this.failed && !this.isFinalAuditComplete()) {
            this.fail("RESULT_FINAL_AUDIT_INCOMPLETE");
        }
        if (this.onTesterReached && !this.failed) {
            if (!this.statisticsAvailable || !this.dealsComplete) {
                this.fail("RESULT_FINAL_DATA_INCOMPLETE");
            } else {
                state = "RECORDED";
            }
        }
        if (this.failed) {
            state = "FAILED";
        }

        string sql = "UPDATE h1_ea_sessions SET recording_state=" + H1EaSql::text(state)
            + ",ended_server_time=" + IntegerToString(TimeCurrent())
            + ",finished_at=" + IntegerToString((long)TimeLocal())
            + ",error_text=" + H1EaSql::optionalText(this.errorText)
            + " WHERE session_uid=" + H1EaSql::text(this.sessionUid);
        if (!H1EaResultStatistics::updateSession(this.database.getHandle(), sql)) {
            this.fail("RESULT_TERMINAL_STATE_SAVE_FAILED");
        } else {
            this.logger.info(__FUNCTION__, "RESULT_" + state + " session=" + this.sessionUid
                + " samples=" + IntegerToString(this.sequence));
        }

        this.database.close();
        this.active = false;
    }

private:
    /** 結果記録専用の一接続。 */
    H1EaDatabaseContext database;

    /** 観測を開始したか。 */
    bool active;

    /** session行の保存を確認したか。 */
    bool sessionInserted;

    /** 一度でも欠落・保存障害が発生したか。 */
    bool failed;

    /** OnTesterに到達したか。期間完走の保証ではない。 */
    bool onTesterReached;

    /** 標準統計の保存を確認したか。 */
    bool statisticsAvailable;

    /** 対象全約定の保存を確認したか。 */
    bool dealsComplete;

    /** 28 Run共通ID。 */
    string sessionUid;

    /** 今回の28 Run IDをSQL整数リストで保持する。 */
    string runIds;

    /** 対象銘柄とMagicの組。 */
    H1EaPositionIdentity identity;

    /** Runに記録したプログラム版。 */
    string programVersion;

    /** 口座通貨。 */
    string accountCurrency;

    /** 口座サーバー。 */
    string accountServer;

    /** 口座レバレッジ。 */
    long leverage;

    /** 起動時口座残高。 */
    double initialBalance;

    /** 起動時サーバー時刻。 */
    datetime startedTime;

    /** 売買開始時刻。 */
    datetime tradeStart;

    /** 保存済みサンプルの連番。 */
    long sequence;

    /** 最終観測時刻。 */
    datetime lastObservedTime;

    /** 最終保存時刻。 */
    datetime lastSavedTime;

    /** 障害状態の再保存を許可する次の時刻。 */
    datetime nextFailureRetryTime;

    /** 直近の保有・注文のIDと数量。 */
    string positionState;

    /** 最初の障害理由。 */
    string errorText;

    /** 通常形式の診断ログ。 */
    Logger logger;

    /**
     * 既存schemaへロック待機なしで接続し、今回のsessionだけを挿入する。
     */
    bool ensureSession() {
        if (this.database.getHandle() == INVALID_HANDLE
                && !this.database.open("mstng-h1-ea-tester.sqlite", false, 0)) {
            return false;
        }

        if (this.sessionInserted) {
            return true;
        }

        string state = "RECORDING";
        if (this.failed) {
            state = "FAILED";
        }

        string sql = "INSERT INTO h1_ea_sessions(session_uid,source_mode,account_currency,account_server,"
            + "leverage,program_version,started_server_time,trade_start_time,initial_balance,sample_interval_seconds,"
            + "recording_state,statistics_available,deals_complete,error_text,recorded_at) VALUES("
            + H1EaSql::text(this.sessionUid) + ",'TESTER'," + H1EaSql::text(this.accountCurrency) + ","
            + H1EaSql::text(this.accountServer) + "," + IntegerToString(this.leverage) + ","
            + H1EaSql::text(this.programVersion) + "," + IntegerToString(this.startedTime) + ","
            + IntegerToString(this.tradeStart) + "," + H1EaSql::real(this.initialBalance) + ",60,"
            + H1EaSql::text(state) + ",0,0," + H1EaSql::optionalText(this.errorText) + ","
            + IntegerToString((long)TimeLocal()) + ")";
        if (!H1EaSql::execute(this.database.getHandle(), sql)) {
            return false;
        }

        this.sessionInserted = true;

        return true;
    }

    /**
     * 最初の障害を保持し、結果記録だけを不完全状態にする。
     */
    void fail(const string fromError) {
        if (!this.failed) {
            this.errorText = fromError;
            this.logger.error(__FUNCTION__, fromError + " session=" + this.sessionUid);
        }
        this.failed = true;

        this.retryFailureState(TimeCurrent(), true);
    }

    /**
     * 失敗状態の保存だけを1分に一度試す。Sleep・繰り返し待機はしない。
     */
    void retryFailureState(const datetime fromNow, const bool fromForce) {
        if (!this.active || (!fromForce && fromNow < this.nextFailureRetryTime)) {
            return;
        }

        this.nextFailureRetryTime = fromNow + 60;
        if (this.ensureSession()) {
            H1EaResultStatistics::updateSession(this.database.getHandle(), "UPDATE h1_ea_sessions SET recording_state='FAILED',error_text="
                + H1EaSql::text(this.errorText) + " WHERE session_uid=" + H1EaSql::text(this.sessionUid));
        }
    }

    /**
     * 全子Runの正常終了と、保存約定に対応する既存DB監査明細の存在を確認する。
     */
    bool isFinalAuditComplete() {
        int handle = this.database.getHandle();
        string scope = "session_uid=" + H1EaSql::text(this.sessionUid);
        long total = 0;
        long stopped = 0;
        long missing = 0;
        if (!H1EaSql::scalar(handle, "SELECT COUNT(*) FROM h1_ea_runs WHERE " + scope, total)
                || total != 28
                || !H1EaSql::scalar(handle, "SELECT COUNT(*) FROM h1_ea_runs WHERE " + scope
                    + " AND id IN (" + this.runIds + ") AND status='STOPPED' AND ended_at IS NOT NULL"
                    + " AND COALESCE(error_text,'')=''", stopped) || stopped != 28) {
            return false;
        }

        // OnTester未到達は約定エクスポート前なので、Runの終了状態だけを確認する。
        if (!this.onTesterReached) {
            return true;
        }

        string sql = "SELECT COUNT(*) FROM h1_ea_deals d WHERE d.session_uid=" + H1EaSql::text(this.sessionUid)
            + " AND d.deal_type IN (0,1) AND NOT EXISTS (SELECT 1 FROM h1_ea_trade_events e"
            + " JOIN h1_ea_trades t ON t.id=e.trade_id JOIN h1_ea_runs r ON r.id=t.created_run_id"
            + " WHERE r.session_uid=d.session_uid AND e.event_type='DEAL_ADD'"
            + " AND e.deal_ticket=d.ticket AND e.position_identifier=d.position_identifier)";
        if (!H1EaSql::scalar(handle, sql, missing) || missing != 0) {
            return false;
        }

        // 保存集合が空または一部欠落した場合も、既存監査側から検出する。
        string reverseSql = "SELECT COUNT(*) FROM h1_ea_trade_events e"
            + " JOIN h1_ea_trades t ON t.id=e.trade_id JOIN h1_ea_runs r ON r.id=t.created_run_id"
            + " WHERE r.session_uid=" + H1EaSql::text(this.sessionUid)
            + " AND e.event_type='DEAL_ADD' AND NOT EXISTS (SELECT 1 FROM h1_ea_deals d"
            + " WHERE d.session_uid=r.session_uid AND d.ticket=e.deal_ticket"
            + " AND d.position_identifier=e.position_identifier AND d.deal_type IN (0,1))";

        return H1EaSql::scalar(handle, reverseSql, missing) && missing == 0;
    }
};

#endif
