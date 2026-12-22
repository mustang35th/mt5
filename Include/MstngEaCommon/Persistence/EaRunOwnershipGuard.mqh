//+------------------------------------------------------------------+
//|                                          EaRunOwnershipGuard.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EARUNOWNERSHIPGUARD_MQH
#define MSTNGEACOMMON_PERSISTENCE_EARUNOWNERSHIPGUARD_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * M5・M15・H1の書込開始時に、Runの所有権・後続Run・取引の範囲を確認する。
 */
template<typename RunEntity, typename RunDao, typename TradeEntity, typename TradeDao>
class EaRunOwnershipGuard {
public:
    /**
     * 同じcontextを所有する有効なRunが存在するか、取得開始時刻を基準に照合する。
     */
    static bool countActive(const int fromHandle, const string fromRuns, const string fromContext,
            const long fromNow, long &fromCount) {
        return EaSql::scalar(fromHandle,
            "SELECT COUNT(*) FROM " + fromRuns + " WHERE context_key=" + EaSql::text(fromContext)
            + " AND status='RUNNING' AND lease_expires_at>" + IntegerToString(fromNow), fromCount);
    }

    /**
     * 期限切れRunを終了し、同じ時刻から60秒間のLeaseを取得する。
     */
    static bool insertRun(const int fromHandle, const string fromRuns, RunEntity &fromRun, const long fromNow) {
        fromRun.status = "RUNNING";
        fromRun.heartbeatAt = fromNow;
        fromRun.leaseExpiresAt = fromNow + 60;
        if (fromRun.startedAt == 0) {
            fromRun.startedAt = fromNow;
        }

        string sql = "UPDATE " + fromRuns + " SET status='INTERRUPTED',ended_at="
            + IntegerToString(fromNow) + ",error_text=error_text||'|LEASE_EXPIRED' WHERE context_key="
            + EaSql::text(fromRun.contextKey)
            + " AND status='RUNNING' AND lease_expires_at<=" + IntegerToString(fromNow);

        return EaSql::execute(fromHandle, sql)
            && RunDao::insert(fromHandle, fromRun);
    }

    /**
     * Runの稼働状態と期限を、呼出元の基準時刻で確認する。
     */
    static bool hasLease(const int fromHandle, const string fromRuns, const long fromRunId,
            const datetime fromNow, string &fromFailure) {
        long count = 0;
        if (!EaSql::scalar(fromHandle,
            "SELECT COUNT(*) FROM " + fromRuns + " WHERE id=" + IntegerToString(fromRunId)
            + " AND status='RUNNING' AND lease_expires_at>" + IntegerToString((long)fromNow),
            count)) {
            fromFailure = "LEASE_READ_FAILED";
            return false;
        }

        if (count != 1) {
            fromFailure = "LEASE_NOT_OWNED";
            return false;
        }

        return true;
    }

    /**
     * 同じtransactionでRunのscopeと必要なLeaseを確認する。
     */
    static bool beginOwned(const int fromHandle, const string fromRuns,
            const long fromRunId, const bool fromRequireLease,
            const string fromContext, string &fromFailure) {
        if (!EaTransactionManager::begin(fromHandle, fromFailure)) {
            return false;
        }

        RunEntity run;
        bool found = false;
        if (!RunDao::load(fromHandle,
                "id=" + IntegerToString(fromRunId), run, found)) {
            return EaTransactionManager::complete(fromHandle, false, "RUN_SCOPE_READ_FAILED", fromFailure);
        }

        bool success = found && run.contextKey == fromContext;
        if (success) {
            long successors = 0;
            if (!EaSql::scalar(fromHandle,
                    "SELECT COUNT(*) FROM " + fromRuns + " WHERE context_key="
                    + EaSql::text(fromContext) + " AND id>" + IntegerToString(fromRunId), successors)) {
                return EaTransactionManager::complete(fromHandle, false, "RUN_SUCCESSOR_READ_FAILED", fromFailure);
            }

            if (successors > 0) {
                EaTransactionManager::rollback(fromHandle);
                fromFailure = "SNAPSHOT_OWNER_SUPERSEDED";
                return false;
            }
        }

        if (success && fromRequireLease) {
            success = run.status == "RUNNING" && run.leaseExpiresAt > (long)TimeLocal();
        }
        if (!success) {
            EaTransactionManager::rollback(fromHandle);
            fromFailure = "RUN_SCOPE_OR_LEASE_LOST";
            return false;
        }

        return true;
    }

    /**
     * 後発Runの所有権を維持し、同contextのCLOSEDをtransaction内で読み直す。
     * Testerの別Runやactive Tradeを過去約定の補完対象にしない。
     */
    static bool beginClosedDealAudit(const int fromHandle, const string fromRuns,
            const long fromRunId, const long fromTradeId,
            RunEntity &fromRun, TradeEntity &fromTrade, string &fromFailure) {
        if (fromRunId <= 0 || fromTradeId <= 0) {
            fromFailure = "CLOSED_DEAL_AUDIT_ID_INVALID";
            return false;
        }

        bool found = false;
        if (!RunDao::load(fromHandle, "id=" + IntegerToString(fromRunId),
                fromRun, found) || !found) {
            fromFailure = "CLOSED_DEAL_AUDIT_RUN_READ_FAILED";
            return false;
        }

        if (!EaRunOwnershipGuard<RunEntity, RunDao, TradeEntity, TradeDao>::beginOwned(fromHandle, fromRuns,
                fromRunId, false,
                fromRun.contextKey, fromFailure)) {
            return false;
        }

        if (!TradeDao::load(fromHandle, "id=" + IntegerToString(fromTradeId),
                fromTrade, found) || !found || fromTrade.contextKey != fromRun.contextKey
                || fromTrade.status != "CLOSED") {
            return EaTransactionManager::complete(fromHandle, false, "CLOSED_DEAL_AUDIT_TRADE_SCOPE_INVALID", fromFailure);
        }

        return true;
    }
};

#endif
