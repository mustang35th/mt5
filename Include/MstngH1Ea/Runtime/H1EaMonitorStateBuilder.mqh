//+------------------------------------------------------------------+
//|                                      H1EaMonitorStateBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EAMONITORSTATEBUILDER_MQH
#define MSTNGH1EA_RUNTIME_H1EAMONITORSTATEBUILDER_MQH

#include <Mstng\Database\Entity\H1Ea\H1EaTradeEntity.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>
#include <MstngH1Ea\Runtime\H1EaPreparationState.mqh>

/**
 * 表示用にH1の復元取引・停止理由・準備状態を組み立てる。
 */
class H1EaMonitorStateBuilder {
public:
    /**
     * 復元済み取引の表示項目だけをコピーする。
     */
    static void applyTrade(H1EaMonitorSymbolState &fromState, const H1EaTradeEntity &fromTrade) {
        fromState.tradeStatus = fromTrade.status;
        fromState.tradeSide = fromTrade.side;
        fromState.stopLoss = fromTrade.currentStopLoss;
        fromState.pendingStopLossKind = fromTrade.pendingStopLossKind;
        fromState.pendingStopLoss = fromTrade.pendingStopLoss;
        fromState.tradeError = fromTrade.lastError;
    }

    /**
     * 停止理由を優先順に設定する。準備状態を判定できる場合だけtrueを返す。
     */
    static bool applyAvailability(H1EaMonitorSymbolState &fromState, const bool fromEnabled,
            const bool fromLeaseLost, const bool fromLockHeld, const bool fromAuditLost,
            const bool fromStorageReady, const string fromStorageError, const bool fromSavePending) {
        fromState.category = "STOPPED";
        if (!fromEnabled) {
            fromState.status = "DISABLED";
        } else if (fromLeaseLost) {
            fromState.status = "LEASE_LOST";
        } else if (!fromLockHeld) {
            fromState.status = "LOCK_LOST";
        } else if (fromAuditLost) {
            fromState.status = "AUDIT_STATE_LOST";
        } else if (!fromStorageReady) {
            fromState.status = "WAIT_DB";
            fromState.reason = fromStorageError;
        } else if (fromSavePending) {
            fromState.status = "SAVE_PENDING";
        } else {
            return true;
        }

        return false;
    }

    /**
     * 停止理由のない銘柄で、準備中と監視中を区別する。
     */
    static void applyReadiness(H1EaMonitorSymbolState &fromState, const H1EaPreparationState &fromPreparation,
            const bool fromScheduledWarmup, const bool fromBeforeTradeStart, const bool fromTimerReady,
            const datetime fromCurrentBar, const datetime fromRestoredBar, const string fromAnalysisError) {
        if (fromScheduledWarmup) {
            fromState.status = "WARMUP_LEASE_RESTORE_WAIT";
            if (fromBeforeTradeStart) {
                fromState.category = "PREPARING";
                fromState.status = "WARMUP";
                fromState.reason = fromPreparation.status + " " + fromPreparation.reason;
            }
        } else if (!fromTimerReady) {
            fromState.status = "TIMER_WAIT";
        } else if (fromPreparation.status == "ERROR") {
            fromState.status = "RESOURCE_ERROR";
            fromState.reason = fromPreparation.reason;
        } else {
            fromState.category = "PREPARING";
            if (fromBeforeTradeStart) {
                fromState.status = "WARMUP";
                fromState.reason = fromPreparation.status + " " + fromPreparation.reason;
            } else if (!fromPreparation.historyReady || fromPreparation.h1BarTime != fromCurrentBar) {
                fromState.status = "WAIT_HISTORY";
                fromState.reason = fromPreparation.reason;
            } else if (fromRestoredBar != fromCurrentBar) {
                fromState.status = "WAIT_BAR_DB";
            } else if (fromAnalysisError != "") {
                fromState.status = "WAIT_ANALYSIS";
                fromState.reason = fromAnalysisError;
            } else {
                fromState.category = "WATCH";
                fromState.status = "WATCH";
            }
        }
    }
};

#endif
