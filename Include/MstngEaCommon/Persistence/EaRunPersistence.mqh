//+------------------------------------------------------------------+
//|                                             EaRunPersistence.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EARUNPERSISTENCE_MQH
#define MSTNGEACOMMON_PERSISTENCE_EARUNPERSISTENCE_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * M5・M15・H1の通常Runを取得・延長・終了する。
 * Runの変更はコミット後に反映し、失敗理由の記録は各サービスに委ねる。
 */
template<typename Profile, typename RunEntity, typename OwnershipGuard>
class EaRunPersistence {
public:
    /**
     * 期限切れRunの中断と新RunのLease取得を一括保存する。
     * @param fromBeginFailure 開始失敗時に取得失敗と併せて記録する理由。
     */
    bool acquireRun(const int fromHandle, RunEntity &fromRun, string &fromFailure, string &fromBeginFailure) {
        fromBeginFailure = "";
        if ((fromRun.sessionUid != "" && !EaSql::isHash(fromRun.sessionUid))
                || !EaSql::isHash(fromRun.runUid) || !EaSql::isHash(fromRun.configHash)
                || !EaSql::isHash(fromRun.analysisInputHash)
                || fromRun.configHash != EaSql::hash(fromRun.configText)
                || fromRun.analysisInputHash != EaSql::hash(fromRun.analysisInputText)) {
            fromFailure = "RUN_HASH_INVALID";

            return false;
        }

        if (fromRun.id != 0 || !EaTransactionManager::begin(fromHandle, fromBeginFailure)) {
            fromFailure = "RUN_ALREADY_ACQUIRED_OR_BEGIN_FAILED";

            return false;
        }

        RunEntity candidate = fromRun;
        long now = (long)TimeLocal();
        long activeCount = 0;
        if (!OwnershipGuard::countActive(
                fromHandle, Profile::runs(), candidate.contextKey, now, activeCount)) {
            return EaTransactionManager::complete(fromHandle, false, "RUN_CONTEXT_READ_FAILED", fromFailure);
        }

        if (activeCount > 0) {
            EaTransactionManager::rollback(fromHandle);
            fromFailure = "RUN_CONTEXT_ALREADY_ACTIVE";

            return false;
        }

        bool success = OwnershipGuard::insertRun(
            fromHandle, Profile::runs(), candidate, now);

        if (!EaTransactionManager::complete(fromHandle, success, "RUN_LEASE_ACQUIRE_FAILED", fromFailure)) {
            return false;
        }

        fromRun = candidate;

        return true;
    }

    /**
     * 未失効の今回Runだけを更新する。失効Leaseは復活させない。
     */
    bool heartbeat(const int fromHandle, RunEntity &fromRun, const datetime fromNow, string &fromFailure) {
        if (!EaTransactionManager::begin(fromHandle, fromFailure)) {
            return false;
        }

        string sql = "UPDATE " + Profile::runs() + " SET heartbeat_at=" + IntegerToString((long)fromNow)
            + ",lease_expires_at=" + IntegerToString((long)fromNow + 60)
            + " WHERE id=" + IntegerToString(fromRun.id)
            + " AND status='RUNNING' AND lease_expires_at>" + IntegerToString((long)fromNow);

        long changed = 0;
        bool success = EaSql::execute(fromHandle, sql)
            && EaSql::scalar(fromHandle, "SELECT changes()", changed) && changed == 1;

        if (!EaTransactionManager::complete(fromHandle, success, "RUN_LEASE_HEARTBEAT_FAILED", fromFailure)) {
            return false;
        }

        fromRun.heartbeatAt = (long)fromNow;
        fromRun.leaseExpiresAt = (long)fromNow + 60;

        return true;
    }

    /**
     * 正常終了・初期化失敗を保存しLeaseを解放する。
     */
    bool finishRun(const int fromHandle, const long fromRunId, const string fromStatus, const string fromError,
            string &fromFailure) {
        if (fromStatus != "STOPPED" && fromStatus != "FAILED") {
            fromFailure = "RUN_TERMINAL_STATUS_INVALID";

            return false;
        }

        if (!EaTransactionManager::begin(fromHandle, fromFailure)) {
            return false;
        }

        long now = (long)TimeLocal();
        string sql = "UPDATE " + Profile::runs() + " SET status=" + EaSql::text(fromStatus)
            + ",ended_at=" + IntegerToString(now) + ",error_text=" + EaSql::text(fromError)
            + " WHERE id=" + IntegerToString(fromRunId) + " AND status='RUNNING'";

        bool success = EaSql::execute(fromHandle, sql);

        return EaTransactionManager::complete(fromHandle, success, "RUN_FINISH_FAILED", fromFailure);
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EARUNPERSISTENCE_MQH
