//+------------------------------------------------------------------+
//|                                         EaDealSummaryApplier.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EADEALSUMMARYAPPLIER_MQH
#define MSTNGEACOMMON_RUNTIME_EADEALSUMMARYAPPLIER_MQH

#include <MstngEaCommon\Runtime\EaDealAggregator.mqh>
#include <MstngEaCommon\Runtime\EaPendingStopLossState.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>

/**
 * 全約定の集計値を取引状態へ反映する。監査イベントの保存は呼出側が行う。
 */
class EaDealSummaryApplier {
public:
    /**
     * 数量を検証済みの約定から価格・損益と初回SLを反映する。
     */
    static void applyAmounts(EaTradeState &fromTrade, const EaDealSummary &fromSummary) {
        fromTrade.openPrice = fromSummary.entryValue / fromSummary.entryVolume;
        fromTrade.openedVolume = fromSummary.entryVolume;
        fromTrade.openedAtMsc = fromSummary.firstTime;
        fromTrade.entryDealTicket = EaTextUtil::ticket(fromSummary.firstDeal);
        fromTrade.profit = fromSummary.profit;
        fromTrade.commission = fromSummary.commission;
        fromTrade.swap = fromSummary.swap;
        fromTrade.fee = fromSummary.fee;
        fromTrade.entryOrderTicket = EaTextUtil::ticket(fromSummary.initialOrder);

        if (fromTrade.requestedStopLoss <= 0.0 && fromSummary.initialOrder > 0) {
            double initialStopLoss = 0.0;
            if (HistoryOrderSelect(fromSummary.initialOrder) && HistoryOrderGetDouble(fromSummary.initialOrder, ORDER_SL, initialStopLoss)) {
                fromTrade.requestedStopLoss = initialStopLoss;
            }
        }

        if (fromSummary.exitVolume > 0.0) {
            fromTrade.closePrice = fromSummary.exitValue / fromSummary.exitVolume;
            fromTrade.exitDealTicket = EaTextUtil::ticket(fromSummary.lastDeal);
            fromTrade.brokerCloseReason = fromSummary.lastReason;
        }
    }

    /**
     * ポジション不在かつ決済数量が揃った時だけ決済理由と完了状態を確定する。
     */
    static void applyClose(EaTradeState &fromTrade, const EaDealSummary &fromSummary,
            const bool fromPositionAbsent, const ulong fromMagic, IEaTradePolicy *fromPolicy, bool &fromStored) {
        if (fromPositionAbsent && fromSummary.exitVolume + 0.00000001 >= fromSummary.entryVolume && fromSummary.lastTime > 0) {
            fromTrade.closedAtMsc = fromSummary.lastTime;
            fromTrade.remainingPositionVolume = 0.0;
            fromTrade.closeReason = fromPolicy.closeReason(fromTrade.exitIntentReason,
                fromTrade.stopLossSource, fromSummary.lastReason);
            if (fromTrade.exitIntentReason == "" && fromSummary.lastReason == "EXPERT"
                    && fromSummary.lastMagic != fromMagic) {
                fromTrade.closeReason = "EXTERNAL_CLOSE";
            }
            fromTrade.status = "CLOSED";
            EaPendingStopLossState::clearPending(fromTrade, fromStored);
        }
    }
};

#endif
