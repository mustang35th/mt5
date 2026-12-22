//+------------------------------------------------------------------+
//|                                          EaRunOwnershipGuard.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EARUNOWNERSHIPGUARD_MQH
#define MSTNGEACOMMON_PERSISTENCE_EARUNOWNERSHIPGUARD_MQH

#include <MstngEaCommon\Persistence\EaRunDao.mqh>
#include <MstngEaCommon\Persistence\EaTradeDao.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * M5・M15の書込開始時に、Runの所有権・後続Run・取引の範囲を確認する。
 */
template<typename Profile, typename RunEntity>
class EaRunOwnershipGuard {
public:
    /**
     * 同じtransactionでRunのscopeと必要なLeaseを確認する。
     */
    static bool beginOwned(const int fromHandle, const long fromRunId, const bool fromRequireLease,
            const string fromContext, string &fromFailure) {
        if (!EaTransactionManager::begin(fromHandle, fromFailure)) {
            return false;
        }

        RunEntity run;
        bool found = false;
        if (!EaRunDao<Profile, RunEntity>::load(fromHandle,
                "id=" + IntegerToString(fromRunId), run, found)) {
            return EaTransactionManager::complete(fromHandle, false, "RUN_SCOPE_READ_FAILED", fromFailure);
        }

        bool success = found && run.contextKey == fromContext;
        if (success) {
            long successors = 0;
            if (!EaSql::scalar(fromHandle,
                    "SELECT COUNT(*) FROM " + Profile::runs() + " WHERE context_key="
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
    static bool beginClosedDealAudit(const int fromHandle, const long fromRunId, const long fromTradeId,
            RunEntity &fromRun, EaTradeState &fromTrade, string &fromFailure) {
        if (fromRunId <= 0 || fromTradeId <= 0) {
            fromFailure = "CLOSED_DEAL_AUDIT_ID_INVALID";
            return false;
        }

        bool found = false;
        if (!EaRunDao<Profile, RunEntity>::load(fromHandle, "id=" + IntegerToString(fromRunId),
                fromRun, found) || !found) {
            fromFailure = "CLOSED_DEAL_AUDIT_RUN_READ_FAILED";
            return false;
        }

        if (!EaRunOwnershipGuard<Profile, RunEntity>::beginOwned(fromHandle, fromRunId, false,
                fromRun.contextKey, fromFailure)) {
            return false;
        }

        if (!EaTradeDao<Profile>::load(fromHandle, "id=" + IntegerToString(fromTradeId),
                fromTrade, found) || !found || fromTrade.contextKey != fromRun.contextKey
                || fromTrade.status != "CLOSED") {
            return EaTransactionManager::complete(fromHandle, false, "CLOSED_DEAL_AUDIT_TRADE_SCOPE_INVALID", fromFailure);
        }

        return true;
    }
};

#endif
