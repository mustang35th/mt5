//+------------------------------------------------------------------+
//|                                       H1EaPersistenceService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SERVICE_H1_EA_PERSISTENCE_SERVICE_MQH
#define MSTNG_DATABASE_SERVICE_H1_EA_PERSISTENCE_SERVICE_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\Database\H1EaDatabaseContext.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Persistence\EaClosedDealPersistence.mqh>
#include <MstngEaCommon\Persistence\EaClosedTradeQuery.mqh>
#include <MstngEaCommon\Persistence\EaDecisionPersistence.mqh>
#include <MstngEaCommon\Persistence\EaPersistenceSession.mqh>
#include <MstngEaCommon\Persistence\EaRecoveryReader.mqh>
#include <MstngEaCommon\Persistence\EaRunOwnershipGuard.mqh>
#include <MstngEaCommon\Persistence\EaTradePersistence.mqh>
#include <MstngEaCommon\Persistence\EaTradeQuery.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * H1 EAのLease・判定・取引履歴を短いtransactionで永続化する。
 * broker送信は担当せず、保存完了を送信側へ明示する。
 */
class H1EaPersistenceService {
public:
    /**
     * DBと現行schemaを準備する。Run登録後の再接続時はfalseでDDLを禁止する。
     */
    bool open(const string fromFileName, const bool fromInitializeSchema = true) {
        string failure;
        bool success = this.session.open(fromFileName, fromInitializeSchema, failure);

        return this.applyResult(success, failure);
    }

    /**
     * DBを閉じる。Run終了は明示的にfinishRunで保存する。
     */
    void close() {
        this.session.close();
    }

    /**
     * 接続ハンドルを返す。
     */
    int getHandle() const {
        return this.session.getHandle();
    }

    /**
     * 最後の保存エラーを取得する。
     */
    string getLastError() const {
        return this.session.getLastError();
    }

    /**
     * 期限切れRunの中断と新RunのLease取得を一括保存する。
     */
    bool acquireRun(H1EaRunEntity &fromRun) {
        string failure;
        string beginFailure;
        bool success = this.session.acquireRun(fromRun, failure, beginFailure);

        return this.applyResult(success, failure, beginFailure);
    }

    /**
     * 未失効の今回Runだけを更新する。失効Leaseは復活させない。
     */
    bool heartbeat(H1EaRunEntity &fromRun, const datetime fromNow) {
        string failure;
        bool success = this.session.heartbeat(fromRun, fromNow, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 全通貨Testerの空状態をOS排他Lock下で予約する期限を返す。
     * 売買権限には使わず、通常Leaseへ戻した後だけbroker操作を許可する。
     */
    static datetime getTesterWarmupLeaseExpiresAt() {
        return D'3000.12.31 23:59:59';
    }

    /**
     * 未失効の全通貨Tester RunをTick起点の準備期間用に予約する。
     */
    bool beginTesterWarmupLease(H1EaRunEntity &fromRun, const datetime fromNow) {
        return this.writeTesterWarmupLease(fromRun, fromNow, false,
            H1EaPersistenceService::getTesterWarmupLeaseExpiresAt());
    }

    /**
     * 同じ予約だけを維持し、Tickのない休日を通常Lease失効と誤認しない。
     */
    bool heartbeatTesterWarmupLease(H1EaRunEntity &fromRun, const datetime fromNow) {
        return this.writeTesterWarmupLease(fromRun, fromNow, true,
            H1EaPersistenceService::getTesterWarmupLeaseExpiresAt());
    }

    /**
     * 今回Runの予約を通常60秒Leaseへ戻す。期限切れLeaseは復活させない。
     */
    bool endTesterWarmupLease(H1EaRunEntity &fromRun, const datetime fromNow) {
        return this.writeTesterWarmupLease(fromRun, fromNow, true, fromNow + 60);
    }

    /**
     * 指定Runが現在もLeaseを所有しているかDBで確認する。
     */
    bool hasLease(const long fromRunId, const datetime fromNow) {
        string failure;
        bool success = this.session.hasLease(fromRunId, fromNow, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 初回消費を含むSKIPを確定保存する。既存Decisionは上書きしない。
     */
    bool saveDecision(const long fromRunId, H1EaDecisionEntity &fromDecision) {
        string failure;
        bool success = this.decisionPersistence.saveDecision(this.getHandle(), fromRunId, fromDecision.h1BarTime, fromDecision, failure);

        return this.applyResult(success, failure);
    }

    /**
     * Decision・OPEN_PENDING・ENTRY_REQUESTを同じLease下で一括保存する。
     */
    bool saveEntry(const long fromRunId, H1EaDecisionEntity &fromDecision,
            H1EaTradeEntity &fromTrade, H1EaTradeEventEntity &fromEvent) {
        string failure;
        bool success = this.tradePersistence.saveEntry(this.getHandle(), fromRunId,
            fromDecision, fromTrade, fromEvent, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 取引snapshotと監査Eventを原子的に保存する。
     * Lease不要経路はbroker事実の監査専用であり、送信許可を与えない。
     */
    bool saveTradeEvent(const long fromRunId, H1EaTradeEntity &fromTrade,
            H1EaTradeEventEntity &fromEvent, const bool fromRequireLease = true,
            const bool fromReplayQueuedRequest = false) {
        string failure;
        bool success = this.tradePersistence.saveTradeEvent(this.getHandle(), fromRunId, fromTrade, fromEvent,
            fromRequireLease, fromReplayQueuedRequest, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 保存済みH1バーを確認する。別Runの確定行もそのまま返す。
     */
    bool loadDecision(const string fromContext, const long fromBar,
            H1EaDecisionEntity &fromDecision, bool &fromFound) {
        return this.decisionPersistence.loadDecision(this.getHandle(), fromContext, fromBar, fromDecision, fromFound);
    }

    /**
     * active枠を占める取引を読み取る。
     */
    bool loadActiveTrade(const string fromContext,
            H1EaTradeEntity &fromTrade, bool &fromFound) {
        return H1EaTradeDao::load(this.getHandle(),
            EaTradeQuery::active(fromContext), fromTrade, fromFound);
    }

    /**
     * 現context内でdeal監査未完了のCLOSEDを主キー順に一件取得する。
     * NULLの約定ticketは欠落と推測せず、明示的な監査待ちだけを別途拾う。
     * 起動時の全件監査ではendpointやmarkerに依存せず、途中約定の欠落も再照合する。
     */
    bool loadClosedTradeForDealAudit(const string fromContext, const long fromAfterId,
            H1EaTradeEntity &fromTrade, bool &fromFound, const bool fromFullAudit = false) {
        string failure;
        bool success = EaClosedTradeQuery<H1EaDbProfile, H1EaTradeEntity, H1EaTradeDao>::load(
            this.getHandle(), fromContext, fromAfterId, fromTrade, fromFound, fromFullAudit, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 遅延した途中約定のため、endpointや監査待ちに依存せずCLOSEDを取得する。
     * 指定contextとPosition IDが完全一致する過去取引だけを対象にする。
     */
    bool loadClosedTradeByPosition(const string fromContext, const string fromPositionIdentifier,
            H1EaTradeEntity &fromTrade, bool &fromFound) {
        fromFound = false;

        if (StringLen(fromContext) == 0 || StringLen(fromPositionIdentifier) == 0) {
            return this.fail("CLOSED_DEAL_POSITION_QUERY_INVALID");
        }

        if (!H1EaTradeDao::load(this.getHandle(),
                EaTradeQuery::closedByPosition(fromContext, fromPositionIdentifier), fromTrade, fromFound)) {
            return this.fail("CLOSED_DEAL_POSITION_READ_FAILED");
        }

        return this.session.clearError();
    }

    /**
     * CLOSEDのbroker約定事実だけを追記し、過去Tradeのsnapshotは更新しない。
     * Lease不要の監査専用経路であり、現在の取引状態変更や発注を許可しない。
     */
    bool appendClosedDealEvent(const long fromRunId, const long fromTradeId,
            H1EaTradeEventEntity &fromEvent) {
        string failure;
        bool success = this.closedDealPersistence.appendClosedDealEvent(this.getHandle(), fromRunId, fromTradeId,
            fromEvent, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 全dealの保存成功後に監査待ちだけを解除し、他のエラーやTrade状態を保持する。
     * 呼出側がbroker履歴の全件照合を完了した場合に限って使用する。
     */
    bool completeClosedDealAudit(const long fromRunId, const long fromTradeId) {
        string failure;
        bool success = this.closedDealPersistence.completeClosedDealAudit(this.getHandle(), fromRunId, fromTradeId,
            failure);

        return this.applyResult(success, failure);
    }

    /**
     * 型変換前のpending全7列を、SQLite実型・SQL値付きCanonical Textで取得する。
     * 列名の後の長さは型とSQLリテラルを合わせたUTF-8バイト数とする。
     */
    bool loadPendingRaw(const long fromTradeId, string &fromText) {
        string failure;
        bool success = EaRecoveryReader::loadPendingRaw(this.getHandle(), "h1_ea_trades", H1EaTradeDao::pendingRawColumns(),
            "pending_stop_loss_h1_bar_time", "H1_EA_PENDING_RAW_V1",
            fromTradeId, fromText, failure);

        return this.applyResult(success, failure);
    }

    /**
     * SLまたは注文actionの要求・結果を取得する。
     */
    bool loadEvent(const string fromActionUid, const string fromEventType,
            H1EaTradeEventEntity &fromEvent, bool &fromFound) {
        return H1EaTradeEventDao::load(this.getHandle(),
            EaTradeQuery::eventByAction(fromActionUid, fromEventType), fromEvent, fromFound);
    }

    /**
     * 最後の要求Eventを読み取り、再起動時の送信意図を照合する。
     */
    bool loadLatestTradeEvent(const long fromTradeId, const string fromEventType,
            H1EaTradeEventEntity &fromEvent, bool &fromFound) {
        return H1EaTradeEventDao::load(this.getHandle(),
            EaTradeQuery::latestEvent(fromTradeId, fromEventType), fromEvent, fromFound);
    }

    /**
     * 検出済みの監査欠落があるコンテキストでは初回回数を推測復元しない。
     */
    bool hasAuditGap(const string fromContext, bool &fromFound) {
        return this.session.hasAuditGap(fromContext, fromFound);
    }

    /**
     * Judge OFFを挟んでも同じシグナルの最終回数を復元する。
     */
    bool loadSignalCount(const string fromContext, const long fromReferenceTime,
            const string fromSide, int &fromCount) {
        return this.session.loadSignalCount(fromContext, fromReferenceTime, fromSide, fromCount);
    }

    /**
     * 全保存済みシグナルの回数を復元する。
     */
    bool loadSignalCounts(const string fromContext, long &fromTimes[],
            string &fromSides[], int &fromCounts[]) {
        return this.session.loadSignalCounts(fromContext, fromTimes, fromSides, fromCounts);
    }

    /**
     * 候補跨ぎ決済を要求した最後のH1バーを復元する。
     */
    bool loadCrossBlockedBar(const string fromContext, datetime &fromBar) {
        return this.session.loadCrossBlockedBar(fromContext, fromBar);
    }

    /**
     * 正常終了・初期化失敗を保存しLeaseを解放する。
     */
    bool finishRun(const long fromRunId, const string fromStatus, const string fromError) {
        string failure;
        bool success = this.session.finishRun(fromRunId, fromStatus, fromError, failure);

        return this.applyResult(success, failure);
    }

private:
    /** DB接続と通常Runの管理。 */
    EaPersistenceSession<H1EaDatabaseContext,
        H1EaDbProfile, H1EaRunEntity,
        EaRunOwnershipGuard<H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao> > session;

    /** 確定判定の保存・読込。 */
    EaDecisionPersistence<H1EaDbProfile, H1EaDecisionEntity, H1EaDecisionDao,
        EaRunOwnershipGuard<H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao> > decisionPersistence;

    /** 取引とイベントの一括保存。 */
    EaTradePersistence<H1EaDbProfile, H1EaDecisionEntity, H1EaTradeEntity, H1EaTradeEventEntity,
        H1EaDecisionDao, H1EaTradeDao, H1EaTradeEventDao,
        EaRunOwnershipGuard<H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao> > tradePersistence;

    /** 決済済み取引の約定監査。 */
    EaClosedDealPersistence<H1EaDbProfile, H1EaRunEntity, H1EaTradeEntity, H1EaTradeEventEntity,
        H1EaTradeDao, H1EaTradeEventDao,
        EaRunOwnershipGuard<H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao> > closedDealPersistence;

    /**
     * 取得開始失敗の詳細を先に出力し、最後に操作の失敗理由を残す。
     */
    bool applyResult(const bool fromSuccess, const string fromFailure, const string fromBeginFailure = "") {
        if (fromSuccess) {
            return this.session.clearError();
        }

        if (fromBeginFailure != "") {
            this.fail(fromBeginFailure);
        }

        return this.fail(fromFailure);
    }

    /**
     * 書込みtransactionを開始する。
     */
    bool begin() {
        string failure;
        if (!EaTransactionManager::begin(this.getHandle(), failure)) {
            return this.fail(failure);
        }

        return true;
    }

    /**
     * 全通貨Testerの正確なRun・予約状態・未失効Leaseを同じtransactionで確認する。
     * 呼出元はOS排他Lockを保持し、予約中のbroker権限を停止する。
     */
    bool writeTesterWarmupLease(H1EaRunEntity &fromRun, const datetime fromNow,
            const bool fromRequireReservation, const datetime fromLeaseExpires) {
        datetime reservedExpiry = H1EaPersistenceService::getTesterWarmupLeaseExpiresAt();
        if (!Util::isStrategyTester() || fromRun.sourceMode != "TESTER"
                || fromRun.id <= 0 || !H1EaSql::isHash(fromRun.runUid)
                || !H1EaSql::isHash(fromRun.sessionUid)
                || StringFind(fromRun.contextKey, "H1_EA_CONTEXT_V1|TESTER|" + fromRun.runUid + "|") != 0
                || fromNow <= 0 || fromLeaseExpires <= fromNow
                || fromRun.leaseExpiresAt <= (long)fromNow
                || (fromRequireReservation && fromRun.leaseExpiresAt != (long)reservedExpiry)
                || (!fromRequireReservation && fromRun.leaseExpiresAt == (long)reservedExpiry)) {
            return this.fail("RUN_TESTER_WARMUP_SCOPE_OR_LEASE_INVALID");
        }

        if (!this.begin()) {
            return false;
        }

        string sql = "UPDATE h1_ea_runs SET heartbeat_at=" + IntegerToString((long)fromNow)
            + ",lease_expires_at=" + IntegerToString((long)fromLeaseExpires)
            + " WHERE id=" + IntegerToString(fromRun.id)
            + " AND run_uid=" + H1EaSql::text(fromRun.runUid)
            + " AND session_uid=" + H1EaSql::text(fromRun.sessionUid)
            + " AND context_key=" + H1EaSql::text(fromRun.contextKey)
            + " AND source_mode='TESTER' AND status='RUNNING'"
            + " AND lease_expires_at=" + IntegerToString(fromRun.leaseExpiresAt)
            + " AND lease_expires_at>" + IntegerToString((long)fromNow);
        long changed = 0;
        bool success = H1EaSql::execute(this.getHandle(), sql)
            && H1EaSql::scalar(this.getHandle(), "SELECT changes()", changed) && changed == 1;

        if (!this.complete(success, "RUN_TESTER_WARMUP_LEASE_FAILED")) {
            return false;
        }

        fromRun.heartbeatAt = (long)fromNow;
        fromRun.leaseExpiresAt = (long)fromLeaseExpires;

        return true;
    }

    /**
     * commit失敗を含む途中失敗を必ずrollbackする。
     */
    bool complete(const bool fromSuccess, const string fromReason) {
        string failure;
        bool success = EaTransactionManager::complete(this.getHandle(), fromSuccess, fromReason, failure);

        return this.applyResult(success, failure);
    }

    /**
     * エラー理由を運用ログへ保存する。
     */
    bool fail(const string fromReason) {
        return this.session.recordFailure(__FUNCTION__, fromReason);
    }
};

#endif
