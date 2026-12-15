//+------------------------------------------------------------------+
//|                                   Mtf3In3AlertSnapshotWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_SNAPSHOT_WRITER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_SNAPSHOT_WRITER_MQH

#include <Mstng\Database\Entity\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3AlertSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版アラートの保存期間判定とスナップショット保存・結果通知を担当する。
 * DB接続・Run・分析・進捗の所有権は取得せず、呼び出し時に借用する。
 */
class Mtf3In3AlertSnapshotWriter {
public:
    /**
     * 保存開始日時と一度だけ記録するログの状態を初期化する。
     */
    Mtf3In3AlertSnapshotWriter() {
        this.saveStartTime = 0;
        this.reset();
    }

    /**
     * 設定された保存開始サーバー日時とログの市場情報を設定する。
     */
    void initialize(MarketContext &fromMarketContext, const datetime fromSaveStartTime) {
        this.saveStartTime = fromSaveStartTime;
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(fromMarketContext);
        this.reset();
    }

    /**
     * DB解放・再接続時に到達と初回保存の記録状態を消去する。設定日時は維持する。
     */
    void reset() {
        this.databaseSavePeriodReached = false;
        this.databaseFirstSnapshotSaved = false;
    }

    /**
     * 分析後の現在足が保存対象か判定し、対象期間への初回到達を記録する。
     * アラート非成立時にも呼び、売買判定・CSV出力は制限しない。
     */
    bool isSaveAllowed(ElliotAll *fromElliotAll, const bool fromEnabled, const bool fromReady) {
        bool isDatabaseSaveAllowed = false;
        if (fromEnabled
                && fromReady
                && fromElliotAll != NULL
                && fromElliotAll.isAnalysisSucceeded
                && fromElliotAll.elliotCurrent != NULL) {
            datetime currentBarTime =
                fromElliotAll.elliotCurrent.currentOhlcBarTime;
            isDatabaseSaveAllowed =
                this.isDatabaseSaveTimeReached(currentBarTime);

            if (isDatabaseSaveAllowed
                    && this.getEffectiveDatabaseSaveStartTime() > 0
                    && !this.databaseSavePeriodReached) {
                this.databaseSavePeriodReached = true;
                this.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "ZigZagElliot database save period reached. start=%s currentBar=%s",
                        this.formatDatabaseSaveStartTime(
                            this.getEffectiveDatabaseSaveStartTime()
                        ),
                        TimeToString(currentBarTime, TIME_DATE | TIME_SECONDS)
                    )
                );
            }
        }

        return isDatabaseSaveAllowed;
    }

    /**
     * 保存対象と判定済みのアラートを固定し、元分析と補正分析を一括保存する。
     * 保存成功後だけ進捗へ通知する。保存失敗は呼出元のCSV出力を妨げない。
     * 各ポインタは呼出元が初期化済みのものを渡す。進捗はNULLでもよい。
     */
    void save(ElliotAll *fromElliotAll, Mtf3In3AlertResult &fromResult,
            ExpertAdvisorMTF_3in3 *fromExpertAdvisor, const H1RangeWarning &fromWarning,
            const ZigZagElliotAlertRunEntity &fromRun, ZigZagElliotAlertDatabaseContext *fromContext,
            ZigZagElliotTesterProgress *fromProgress) {
        Mtf3In3AlertSnapshot snapshot;
        if (!this.buildSnapshot(fromElliotAll, fromResult, fromExpertAdvisor, fromWarning, fromRun, snapshot)) {
            this.logger.error(__FUNCTION__, "MTF_3in3 alert database snapshot build failed");
            return;
        }

        if (!this.persistSnapshot(fromContext, snapshot)) {
            this.logger.error(__FUNCTION__, "MTF_3in3 alert database save failed");
            return;
        }

        this.recordProgress(fromProgress, snapshot, __FUNCTION__);
        this.recordFirstSave(fromRun.id, snapshot.alert.currentBarTime, __FUNCTION__);
    }

    /**
     * 実行モードへ適用するDB保存開始日時を取得する。
     *
     * @return テスターの設定日時。LIVEは0
     */
    datetime getEffectiveDatabaseSaveStartTime() {
        if (!Util::isStrategyTester()) {
            return 0;
        }

        return this.saveStartTime;
    }

    /**
     * DB保存開始日時を設定記録とログ用の文字列へ変換する。
     *
     * @param fromSaveStartTime 保存開始サーバー時刻
     * @return 日時制限なしは0、それ以外は秒までの日時文字列
     */
    static string formatDatabaseSaveStartTime(const datetime fromSaveStartTime) {
        if (fromSaveStartTime == 0) {
            return "0";
        }

        return TimeToString(fromSaveStartTime, TIME_DATE | TIME_SECONDS);
    }

private:
    /** 設定されたテスター保存開始サーバー日時。0は制限なし。 */
    datetime saveStartTime;

    /** 保存対象期間への到達をログへ記録済みの場合true。 */
    bool databaseSavePeriodReached;

    /** 保存開始日時以降の初回保存をログへ記録済みの場合true。 */
    bool databaseFirstSnapshotSaved;

    /** 保存処理のロガー。 */
    Logger logger;

    /**
     * 元分析と採用した補正分析を固定し、保存先Runと判定時点のH1値幅注意を付加する。
     */
    bool buildSnapshot(ElliotAll *fromElliotAll, Mtf3In3AlertResult &fromResult,
            ExpertAdvisorMTF_3in3 *fromExpertAdvisor, const H1RangeWarning &fromWarning,
            const ZigZagElliotAlertRunEntity &fromRun, Mtf3In3AlertSnapshot &fromSnapshot) {
        if (!Mtf3In3AlertSnapshotBuilder::build(fromElliotAll, fromResult, fromRun.runUid,
                "ZIGZAG_ELLIOT", 0, fromExpertAdvisor.alertText, fromSnapshot,
                fromExpertAdvisor.getJudgmentElliotAll(), fromExpertAdvisor.getCorrectionTimeFrame(),
                fromExpertAdvisor.getJudgmentAlertText())) {
            return false;
        }

        fromSnapshot.alert.runId = fromRun.id;
        fromSnapshot.alert.h1RangeWarning = fromWarning;

        return true;
    }

    /**
     * 元分析と補正分析を一括保存し、採番されたIDを同じスナップショットに受け取る。
     */
    bool persistSnapshot(ZigZagElliotAlertDatabaseContext *fromContext, Mtf3In3AlertSnapshot &fromSnapshot) {
        ZigZagElliotAlertPersistenceService *persistenceService = fromContext.getPersistenceService();

        return persistenceService != NULL
            && persistenceService.saveSnapshot(fromSnapshot.alert, fromSnapshot.timeFrames,
                fromSnapshot.points, fromSnapshot.correction, fromSnapshot.correctedTimeFrames,
                fromSnapshot.correctedPoints);
    }

    /**
     * DB保存成功後に進捗を更新する。集計失敗時も保存結果は維持する。
     */
    void recordProgress(ZigZagElliotTesterProgress *fromProgress, const Mtf3In3AlertSnapshot &fromSnapshot,
            const string fromMethod) {
        if (fromProgress != NULL
                && !fromProgress.recordSavedAlert(fromSnapshot.alert.id, fromSnapshot.alert.isEntry == 1)) {
            this.logger.error(fromMethod, "tester progress saved alert counter allocation failed");
        }
    }

    /**
     * テスターの保存開始日時以降の初回保存を一度だけ記録する。
     */
    void recordFirstSave(const long fromRunId, const datetime fromCurrentBarTime, const string fromMethod) {
        if (this.getEffectiveDatabaseSaveStartTime() <= 0 || this.databaseFirstSnapshotSaved) {
            return;
        }

        this.databaseFirstSnapshotSaved = true;
        this.logger.info(fromMethod, StringFormat(
            "ZigZagElliot database first alert saved after tester save start. runId=%I64d currentBar=%s",
            fromRunId, TimeToString(fromCurrentBarTime, TIME_DATE | TIME_SECONDS)));
    }

    /**
     * 取得済みの対象足がテスターのDB保存開始日時に達したか判定する。
     *
     * @param fromCurrentBarTime 分析に使用した現在足の開始サーバー時刻
     * @return LIVE、日時制限なし、または保存対象期間の場合true
     */
    bool isDatabaseSaveTimeReached(const datetime fromCurrentBarTime) {
        if (!Util::isStrategyTester()
                || this.saveStartTime == 0) {
            return true;
        }

        return fromCurrentBarTime > 0
            && fromCurrentBarTime >= this.saveStartTime;
    }
};

#endif
