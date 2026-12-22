//+------------------------------------------------------------------+
//|                                         EaStopLossReconciler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EASTOPLOSSRECONCILER_MQH
#define MSTNGEACOMMON_RUNTIME_EASTOPLOSSRECONCILER_MQH

#include <MstngEa\Domain\PositionSnapshot.mqh>
#include <MstngEaCommon\Runtime\EaPendingStopLossState.mqh>
#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradeEventQueue.mqh>
#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * 既存SLの保護水準と変更要求の根拠を照合し、再設定候補と適用元を復元する。
 */
class EaStopLossReconciler {
public:
    /**
     * 照合待ちの要求がない場合だけ、既存SLを緩めずに保護候補を補う。
     */
    static void restoreProtection(EaTradeState &fromTrade, bool &fromStored,
            const PositionSnapshot &fromPosition, const double fromTickSize, const string fromSource) {
        fromTrade.currentStopLoss = fromPosition.stopLoss;
        fromTrade.stopLossSource = fromSource;

        if (fromTrade.status != "OPEN" && fromTrade.status != "OPEN_PARTIAL") {
            return;
        }

        if (fromTrade.pendingStopLoss > 0.0 && EaProtectionPolicy::protects(fromPosition.isBuy,
                fromPosition.stopLoss, fromTrade.pendingStopLoss, fromTickSize)) {
            EaPendingStopLossState::clearPending(fromTrade, fromStored);
        }

        double protectedLevel = fromTrade.requestedStopLoss;
        string restoreKind = "INITIAL_RESTORE";
        if (fromTrade.status == "OPEN" && fromTrade.lastAppliedTrailStopLoss > 0.0 && (protectedLevel <= 0.0
                || EaProtectionPolicy::protects(fromPosition.isBuy,
                    fromTrade.lastAppliedTrailStopLoss, protectedLevel, fromTickSize))) {
            protectedLevel = fromTrade.lastAppliedTrailStopLoss;
            restoreKind = "TRAIL_RESTORE";
        }

        if (fromTrade.pendingStopLoss > 0.0 && (protectedLevel <= 0.0
                || EaProtectionPolicy::protects(fromPosition.isBuy,
                    fromTrade.pendingStopLoss, protectedLevel, fromTickSize))) {
            return;
        }

        if (protectedLevel <= 0.0 || EaProtectionPolicy::protects(fromPosition.isBuy,
                fromPosition.stopLoss, protectedLevel, fromTickSize)) {
            return;
        }

        EaPendingStopLossState::clearPending(fromTrade, fromStored);
        fromTrade.pendingStopLossKind = restoreKind;
        fromTrade.pendingStopLoss = protectedLevel;
        if (restoreKind == "TRAIL_RESTORE") {
            fromTrade.pendingStopLossBarTime = fromTrade.lastAppliedTrailBarTime;
            fromTrade.pendingStopLossPivotTime = fromTrade.lastAppliedTrailPivotTime;
            fromTrade.pendingStopLossPivotRate = fromTrade.lastAppliedTrailPivotRate;
            fromTrade.pendingStopLossLatestTime = fromTrade.lastAppliedTrailLatestTime;
        }
    }

    /**
     * DBの要求と未保存の要求を順に照合する。
     */
    static bool matchesRequest(const EaTradeState &fromTrade, const PositionSnapshot &fromPosition,
            const string fromActionUid, const double fromTickSize, IEaTradeStore *fromStore,
            const EaTradeEventQueue &fromQueue) {
        bool actionProven = false;
        EaTradeEvent request;
        bool found = false;
        if (fromStore.loadEvent(fromActionUid, "SL_MODIFY_REQUEST", request, found) && found) {
            actionProven = request.positionIdentifier == fromTrade.positionIdentifier
                && MathAbs(request.stopLoss - fromPosition.stopLoss) <= fromTickSize * 0.5;
        }
        if (!actionProven) {
            actionProven = fromQueue.matchesStopLoss(fromActionUid, fromPosition.stopLoss, fromTickSize);
        }

        return actionProven;
    }

    /**
     * 保護水準と要求が一致した場合のみEA由来の変更として記録する。
     */
    static void applyResult(EaTradeState &fromTrade, EaTradeEvent &fromEvent, bool &fromStored,
            const PositionSnapshot &fromPosition, const bool fromProtected, const bool fromOwnAction,
            const string fromTrailSource, const string fromSource) {
        string source = fromSource;
        if (fromProtected && fromOwnAction) {
            if (fromTrade.pendingStopLossKind == "INITIAL_RESTORE") {
                source = "INITIAL_STOP_LOSS";
            } else {
                source = fromTrailSource;
                fromTrade.lastAppliedTrailBarTime = fromTrade.pendingStopLossBarTime;
                fromTrade.lastAppliedTrailStopLoss = fromTrade.pendingStopLoss;
                fromTrade.lastAppliedTrailPivotTime = fromTrade.pendingStopLossPivotTime;
                fromTrade.lastAppliedTrailPivotRate = fromTrade.pendingStopLossPivotRate;
                fromTrade.lastAppliedTrailLatestTime = fromTrade.pendingStopLossLatestTime;
            }
        }

        fromTrade.currentStopLoss = fromPosition.stopLoss;
        fromTrade.stopLossSource = source;
        fromEvent.stopLossSource = source;
        if (fromProtected) {
            EaPendingStopLossState::clearPending(fromTrade, fromStored);
        } else {
            fromTrade.pendingStopLossActionUid = "";
            fromEvent.message = "BROKER_SL_NOT_APPLIED";
        }
    }
};

#endif
