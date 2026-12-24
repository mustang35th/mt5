//+------------------------------------------------------------------+
//|                                         EaPersistenceService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EAPERSISTENCESERVICE_MQH
#define MSTNGEACOMMON_PERSISTENCE_EAPERSISTENCESERVICE_MQH

#include <MstngEaCommon\Persistence\EaClosedDealPersistence.mqh>
#include <MstngEaCommon\Persistence\EaClosedTradeQuery.mqh>
#include <MstngEaCommon\Persistence\EaDatabaseContext.mqh>
#include <MstngEaCommon\Persistence\EaDecisionPersistence.mqh>
#include <MstngEaCommon\Persistence\EaPersistenceSession.mqh>
#include <MstngEaCommon\Persistence\EaRecoveryReader.mqh>
#include <MstngEaCommon\Persistence\EaRunOwnershipGuard.mqh>
#include <MstngEaCommon\Persistence\EaTradePersistence.mqh>
#include <MstngEaCommon\Persistence\EaTradeQuery.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * M5・M15 EAのLease・判定・取引履歴を短いtransactionで永続化する。
 * broker送信は担当せず、保存完了を送信側へ明示する。
 */
template<typename Profile, typename RunEntity, typename DecisionEntity>
class EaPersistenceService : public IEaTradeStore {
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
    virtual string getLastError() const {
        return this.session.getLastError();
    }

    /**
     * 期限切れRunの中断と新RunのLease取得を一括保存する。
     */
    bool acquireRun(RunEntity &fromRun) {
        string failure;
        string beginFailure;
        bool success = this.session.acquireRun(fromRun, failure, beginFailure);

        return this.applyResult(success, failure, beginFailure);
    }

    /**
     * 未失効の今回Runだけを更新する。失効Leaseは復活させない。
     */
    bool heartbeat(RunEntity &fromRun, const datetime fromNow) {
        string failure;
        bool success = this.session.heartbeat(fromRun, fromNow, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 指定Runが現在もLeaseを所有しているかDBで確認する。
     */
    virtual bool hasLease(const long fromRunId, const datetime fromNow) {
        string failure;
        bool success = this.session.hasLease(fromRunId, fromNow, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 初回消費を含むSKIPを確定保存する。既存Decisionは上書きしない。
     */
    bool saveDecision(const long fromRunId, DecisionEntity &fromDecision) {
        string failure;
        bool success = this.decisionPersistence.saveDecision(this.getHandle(), fromRunId, fromDecision.barTime, fromDecision, failure);

        return this.applyResult(success, failure);
    }

    /**
     * Decision・OPEN_PENDING・ENTRY_REQUESTを同じLease下で一括保存する。
     */
    bool saveEntry(const long fromRunId, DecisionEntity &fromDecision,
            EaTradeState &fromTrade, EaTradeEvent &fromEvent) {
        string failure;
        bool success = this.tradePersistence.saveEntry(this.getHandle(), fromRunId,
            fromDecision, fromTrade, fromEvent, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 取引snapshotと監査Eventを原子的に保存する。
     * Lease不要経路はbroker事実の監査専用であり、送信許可を与えない。
     */
    virtual bool saveTradeEvent(const long fromRunId, EaTradeState &fromTrade,
            EaTradeEvent &fromEvent, const bool fromRequireLease = true,
            const bool fromReplayQueuedRequest = false) {
        string failure;
        bool success = this.tradePersistence.saveTradeEvent(this.getHandle(), fromRunId, fromTrade, fromEvent,
            fromRequireLease, fromReplayQueuedRequest, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 保存済みの対象バーを確認する。別Runの確定行もそのまま返す。
     */
    bool loadDecision(const string fromContext, const long fromBar,
            DecisionEntity &fromDecision, bool &fromFound) {
        return this.decisionPersistence.loadDecision(this.getHandle(), fromContext, fromBar, fromDecision, fromFound);
    }

    /**
     * active枠を占める取引を読み取る。
     */
    virtual bool loadActiveTrade(const string fromContext,
            EaTradeState &fromTrade, bool &fromFound) {
        return EaTradeDao<Profile>::load(this.getHandle(),
            EaTradeQuery::active(fromContext), fromTrade, fromFound);
    }

    /**
     * 現context内でdeal監査未完了のCLOSEDを主キー順に一件取得する。
     * NULLの約定ticketは欠落と推測せず、明示的な監査待ちだけを別途拾う。
     * 起動時の全件監査ではendpointやmarkerに依存せず、途中約定の欠落も再照合する。
     */
    virtual bool loadClosedTradeForDealAudit(const string fromContext, const long fromAfterId,
            EaTradeState &fromTrade, bool &fromFound, const bool fromFullAudit = false) {
        string failure;
        bool success = EaClosedTradeQuery<Profile, EaTradeState, EaTradeDao<Profile> >::load(
            this.getHandle(), fromContext, fromAfterId, fromTrade, fromFound, fromFullAudit, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 遅延した途中約定のため、endpointや監査待ちに依存せずCLOSEDを取得する。
     * 指定contextとPosition IDが完全一致する過去取引だけを対象にする。
     */
    virtual bool loadClosedTradeByPosition(const string fromContext, const string fromPositionIdentifier,
            EaTradeState &fromTrade, bool &fromFound) {
        fromFound = false;

        if (StringLen(fromContext) == 0 || StringLen(fromPositionIdentifier) == 0) {
            return this.fail("CLOSED_DEAL_POSITION_QUERY_INVALID");
        }

        if (!EaTradeDao<Profile>::load(this.getHandle(),
                EaTradeQuery::closedByPosition(fromContext, fromPositionIdentifier), fromTrade, fromFound)) {
            return this.fail("CLOSED_DEAL_POSITION_READ_FAILED");
        }

        return this.session.clearError();
    }

    /**
     * CLOSEDのbroker約定事実だけを追記し、過去Tradeのsnapshotは更新しない。
     * Lease不要の監査専用経路であり、現在の取引状態変更や発注を許可しない。
     */
    virtual bool appendClosedDealEvent(const long fromRunId, const long fromTradeId,
            EaTradeEvent &fromEvent) {
        string failure;
        bool success = this.closedDealPersistence.appendClosedDealEvent(this.getHandle(), fromRunId, fromTradeId,
            fromEvent, failure);

        return this.applyResult(success, failure);
    }

    /**
     * 全dealの保存成功後に監査待ちだけを解除し、他のエラーやTrade状態を保持する。
     * 呼出側がbroker履歴の全件照合を完了した場合に限って使用する。
     */
    virtual bool completeClosedDealAudit(const long fromRunId, const long fromTradeId) {
        string failure;
        bool success = this.closedDealPersistence.completeClosedDealAudit(this.getHandle(), fromRunId, fromTradeId,
            failure);

        return this.applyResult(success, failure);
    }

    /**
     * 型変換前のpending全7列を、SQLite実型・SQL値付きCanonical Textで取得する。
     * 列名の後の長さは型とSQLリテラルを合わせたUTF-8バイト数とする。
     */
    virtual bool loadPendingRaw(const long fromTradeId, string &fromText) {
        string failure;
        bool success = EaRecoveryReader::loadPendingRaw(this.getHandle(), Profile::trades(), EaTradeDao<Profile>::pendingRawColumns(),
            "pending_stop_loss_bar_time", Profile::label() + "_EA_PENDING_RAW_V1",
            fromTradeId, fromText, failure);

        return this.applyResult(success, failure);
    }

    /**
     * SLまたは注文actionの要求・結果を取得する。
     */
    virtual bool loadEvent(const string fromActionUid, const string fromEventType,
            EaTradeEvent &fromEvent, bool &fromFound) {
        return EaTradeEventDao<Profile>::load(this.getHandle(),
            EaTradeQuery::eventByAction(fromActionUid, fromEventType), fromEvent, fromFound);
    }

    /**
     * 最後の要求Eventを読み取り、再起動時の送信意図を照合する。
     */
    virtual bool loadLatestTradeEvent(const long fromTradeId, const string fromEventType,
            EaTradeEvent &fromEvent, bool &fromFound) {
        return EaTradeEventDao<Profile>::load(this.getHandle(),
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
     * 候補跨ぎ決済を要求した最後の対象バーを復元する。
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

    /**
     * 既存SQLと文字列形式で未完了要求をaction UID順に返す。
     */
    virtual string unresolvedActionsText(const long fromTradeId) {
        if (this.getHandle() == INVALID_HANDLE) {
            return "~";
        }

        string sql = "SELECT requested.action_uid FROM " + Profile::tradeEvents() + " requested WHERE requested.trade_id="
            + IntegerToString(fromTradeId)
            + " AND requested.event_type IN ('ENTRY_REQUEST','SL_MODIFY_REQUEST','EXIT_REQUEST')"
            + " AND NOT EXISTS(SELECT 1 FROM " + Profile::tradeEvents() + " resolved WHERE resolved.action_uid=requested.action_uid"
            + " AND resolved.event_type=REPLACE(requested.event_type,'_REQUEST','_RESULT')) ORDER BY requested.action_uid";
        int handle = DatabasePrepare(this.getHandle(), sql);
        if (handle == INVALID_HANDLE) {
            return "~";
        }

        string result = "";
        while (true) {
            ResetLastError();
            if (!DatabaseRead(handle)) {
                int errorCode = GetLastError();
                DatabaseFinalize(handle);
                if (errorCode != ERR_DATABASE_NO_MORE_DATA) {
                    return "~";
                }

                return result;
            }

            string actionUid;
            if (!DatabaseColumnText(handle, 0, actionUid)) {
                DatabaseFinalize(handle);
                return "~";
            }

            EaTextUtil::appendField(result, "action_uid", actionUid);
        }
    }

protected:
    /**
     * 既存の時間足別クラス名で保存失敗を記録する。
     */
    virtual bool fail(const string fromReason) = 0;

    /**
     * エラー理由を保持し、時間足別の呼び出し元で運用ログへ出力する。
     */
    bool recordFailure(const string fromMethod, const string fromReason) {
        return this.session.recordFailure(fromMethod, fromReason);
    }

private:
    /** DB接続と通常Runの管理。 */
    EaPersistenceSession<EaDatabaseContext<Profile, RunEntity, DecisionEntity>,
        Profile, RunEntity,
        EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> > > session;

    /** 確定判定の保存・読込。 */
    EaDecisionPersistence<Profile, DecisionEntity, EaDecisionDao<Profile, DecisionEntity>,
        EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> > > decisionPersistence;

    /** 取引とイベントの一括保存。 */
    EaTradePersistence<Profile, DecisionEntity, EaTradeState, EaTradeEvent,
        EaDecisionDao<Profile, DecisionEntity>, EaTradeDao<Profile>, EaTradeEventDao<Profile>,
        EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> > > tradePersistence;

    /** 決済済み取引の約定監査。 */
    EaClosedDealPersistence<Profile, RunEntity, EaTradeState, EaTradeEvent,
        EaTradeDao<Profile>, EaTradeEventDao<Profile>,
        EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> > > closedDealPersistence;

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
};

#endif
