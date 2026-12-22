//+------------------------------------------------------------------+
//|                                       EaPendingStopLossState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAPENDINGSTOPLOSSSTATE_MQH
#define MSTNGEACOMMON_RUNTIME_EAPENDINGSTOPLOSSSTATE_MQH

#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * 保留中のSL候補を検証し、イベント記録と復旧時の退避に使う。
 */
class EaPendingStopLossState {
public:
    /**
     * 保護候補の列を一括解除する。
     */
    static void clearPending(EaTradeState &fromTrade, bool &fromStored) {
        fromStored = false;
        fromTrade.pendingStopLossKind = "";
        fromTrade.pendingStopLossBarTime = 0;
        fromTrade.pendingStopLoss = 0.0;
        fromTrade.pendingStopLossPivotTime = 0;
        fromTrade.pendingStopLossPivotRate = 0.0;
        fromTrade.pendingStopLossLatestTime = 0;
        fromTrade.pendingStopLossActionUid = "";
    }

    /**
     * candidate情報を送信・評価Eventへ残す。
     */
    static void copyPendingToEvent(const EaTradeState &fromTrade, EaTradeEvent &fromEvent, const bool fromModify) {
        fromEvent.stopLoss = fromTrade.pendingStopLoss;
        fromEvent.barTime = fromTrade.pendingStopLossBarTime;
        fromEvent.pivotBarTime = fromTrade.pendingStopLossPivotTime;
        fromEvent.pivotRate = fromTrade.pendingStopLossPivotRate;
        fromEvent.latestPointBarTime = fromTrade.pendingStopLossLatestTime;
        if (fromModify) {
            fromEvent.stopLossActionKind = fromTrade.pendingStopLossKind;
        }
    }

    /**
     * 構造不正なpendingは送信せず隔離する。
     */
    static bool pendingStructureValid(const EaTradeState &fromTrade, const double fromTickSize,
            const double fromPipSize) {
        if (fromTrade.pendingStopLossKind == "") {
            return fromTrade.pendingStopLoss == 0.0 && fromTrade.pendingStopLossBarTime == 0
                && fromTrade.pendingStopLossPivotTime == 0 && fromTrade.pendingStopLossPivotRate == 0.0
                && fromTrade.pendingStopLossLatestTime == 0 && fromTrade.pendingStopLossActionUid == "";
        }

        if (!MathIsValidNumber(fromTrade.pendingStopLoss) || fromTrade.pendingStopLoss <= 0.0
                || fromTickSize <= 0.0 || fromPipSize <= 0.0) {
            return false;
        }

        double tickCount = fromTrade.pendingStopLoss / fromTickSize;
        if (MathAbs(tickCount - MathRound(tickCount)) > 0.000001) {
            return false;
        }

        if (fromTrade.pendingStopLossKind == "INITIAL_RESTORE") {
            return fromTrade.pendingStopLossBarTime == 0 && fromTrade.pendingStopLossPivotTime == 0
                && fromTrade.pendingStopLossPivotRate == 0.0 && fromTrade.pendingStopLossLatestTime == 0;
        }

        return (fromTrade.pendingStopLossKind == "TRAIL_CANDIDATE" || fromTrade.pendingStopLossKind == "TRAIL_RESTORE")
            && fromTrade.pendingStopLossBarTime > 0 && fromTrade.pendingStopLossPivotTime > 0
            && fromTrade.pendingStopLossPivotRate > 0.0
            && fromTrade.pendingStopLossLatestTime > fromTrade.pendingStopLossPivotTime;
    }

    /**
     * 隔離前の各pending列を値付きで保持する。
     */
    static string pendingText(const EaTradeState &fromTrade, const string fromBarField) {
        return "pending_stop_loss_kind:TEXT=" + fromTrade.pendingStopLossKind
            + "|" + fromBarField + ":INTEGER=" + IntegerToString(fromTrade.pendingStopLossBarTime)
            + "|pending_stop_loss:REAL=" + DoubleToString(fromTrade.pendingStopLoss, 8)
            + "|pending_stop_loss_pivot_time:INTEGER=" + IntegerToString(fromTrade.pendingStopLossPivotTime)
            + "|pending_stop_loss_pivot_rate:REAL=" + DoubleToString(fromTrade.pendingStopLossPivotRate, 8)
            + "|pending_stop_loss_latest_time:INTEGER=" + IntegerToString(fromTrade.pendingStopLossLatestTime)
            + "|pending_stop_loss_action_uid:TEXT=" + fromTrade.pendingStopLossActionUid;
    }
};

#endif
