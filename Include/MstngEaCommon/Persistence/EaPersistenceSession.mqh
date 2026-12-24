//+------------------------------------------------------------------+
//|                                         EaPersistenceSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_PERSISTENCE_SESSION_MQH
#define MSTNG_EA_PERSISTENCE_SESSION_MQH

#include <Mstng\Log\Logger.mqh>
#include <MstngEaCommon\Persistence\EaRecoveryReader.mqh>
#include <MstngEaCommon\Persistence\EaRunPersistence.mqh>

/**
 * 各EAのDB接続・通常Run・復元照会を同じ接続で扱う。
 * エラーの出力元は各サービスに委ね、参照だけの照会では直前のエラーを消さない。
 */
template<typename Context, typename Profile, typename RunEntity, typename OwnershipGuard>
class EaPersistenceSession {
public:
    /**
     * 未接続状態で初期化する。
     */
    EaPersistenceSession() {
        this.lastError = "";
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 再接続時は既存スキーマを変更しない。
     */
    bool open(const string fromFileName, const bool fromInitializeSchema, string &fromFailure) {
        if (!this.context.open(fromFileName, fromInitializeSchema)) {
            fromFailure = "DATABASE_OPEN_OR_SCHEMA_FAILED";

            return false;
        }

        return true;
    }

    /**
     * DBを閉じる。Run終了は明示的にfinishRunで保存する。
     */
    void close() {
        this.context.close();
    }

    /**
     * 接続ハンドルを返す。
     */
    int getHandle() const {
        return this.context.getHandle();
    }

    /**
     * 最後の保存エラーを取得する。
     */
    string getLastError() const {
        return this.lastError;
    }

    /**
     * 開始失敗時は個別の原因と取得失敗を順番に呼び出し元へ返す。
     */
    bool acquireRun(RunEntity &fromRun, string &fromFailure, string &fromBeginFailure) {
        return this.runPersistence.acquireRun(this.getHandle(), fromRun, fromFailure, fromBeginFailure);
    }

    /**
     * 通常Runの未失効Leaseだけを延長する。
     */
    bool heartbeat(RunEntity &fromRun, const datetime fromNow, string &fromFailure) {
        return this.runPersistence.heartbeat(this.getHandle(), fromRun, fromNow, fromFailure);
    }

    /**
     * 同じ時間足のRunテーブルで管理権を確認する。
     */
    bool hasLease(const long fromRunId, const datetime fromNow, string &fromFailure) {
        return OwnershipGuard::hasLease(this.getHandle(), Profile::runs(), fromRunId, fromNow, fromFailure);
    }

    /**
     * 終了状態を保存する。
     */
    bool finishRun(const long fromRunId, const string fromStatus, const string fromError, string &fromFailure) {
        return this.runPersistence.finishRun(this.getHandle(), fromRunId, fromStatus, fromError, fromFailure);
    }

    /**
     * 検出済みの監査欠落があるコンテキストでは初回回数を推測復元しない。
     */
    bool hasAuditGap(const string fromContext, bool &fromFound) {
        return EaRecoveryReader::hasAuditGap(this.getHandle(), Profile::runs(), fromContext, fromFound);
    }

    /**
     * Judge OFFを挟んでも同じシグナルの最終回数を復元する。
     */
    bool loadSignalCount(const string fromContext, const long fromReferenceTime,
            const string fromSide, int &fromCount) {
        return EaRecoveryReader::loadSignalCount(this.getHandle(), Profile::decisions(),
            fromContext, fromReferenceTime, fromSide, fromCount);
    }

    /**
     * 全保存済みシグナルの回数を復元する。
     */
    bool loadSignalCounts(const string fromContext, long &fromTimes[],
            string &fromSides[], int &fromCounts[]) {
        return EaRecoveryReader::loadSignalCounts(this.getHandle(), Profile::decisions(),
            fromContext, fromTimes, fromSides, fromCounts);
    }

    /**
     * 候補跨ぎ決済を要求した最後の対象バーを復元する。
     */
    bool loadCrossBlockedBar(const string fromContext, datetime &fromBar) {
        return EaRecoveryReader::loadCrossBlockedBar(this.getHandle(), Profile::tradeEvents(), Profile::trades(),
            Profile::barSeconds(), fromContext, fromBar);
    }

    /**
     * エラーを更新する操作が成功したときだけ直前のエラーを消す。
     */
    bool clearError() {
        this.lastError = "";

        return true;
    }

    /**
     * エラー理由を保持し、時間足別の呼び出し元で運用ログへ出力する。
     */
    bool recordFailure(const string fromMethod, const string fromReason) {
        this.lastError = fromReason;
        this.logger.error(fromMethod, fromReason);

        return false;
    }

private:
    /** 接続とスキーマ管理。 */
    Context context;

    /** 通常Runの取得・延長・終了。 */
    EaRunPersistence<Profile, RunEntity, OwnershipGuard> runPersistence;

    /** 最後のエラー識別値。 */
    string lastError;

    /** 運用ログ。 */
    Logger logger;
};

#endif // MSTNG_EA_PERSISTENCE_SESSION_MQH
