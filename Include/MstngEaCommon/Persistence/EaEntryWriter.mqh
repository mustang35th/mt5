//+------------------------------------------------------------------+
//|                                                EaEntryWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EAENTRYWRITER_MQH
#define MSTNGEACOMMON_PERSISTENCE_EAENTRYWRITER_MQH

/**
 * 保存用コピーに判定・取引のIDを発行して発注要求と結び付ける。呼出側で明細保存と確定を行う。
 */
template<typename DecisionEntity, typename TradeEntity, typename EventEntity, typename DecisionDao, typename TradeDao>
class EaEntryWriter {
public:
    /**
     * 判定・取引の順で保存し、仮IDを確定IDに置き換える。
     */
    static bool prepare(const int fromHandle, const long fromRunId, DecisionEntity &fromDecision,
            TradeEntity &fromTrade, EventEntity &fromEvent) {
        fromDecision.runId = fromRunId;

        bool success = DecisionDao::insert(fromHandle, fromDecision);
        if (success) {
            fromTrade.createdRunId = fromRunId;
            fromTrade.decisionId = fromDecision.id;
            success = TradeDao::insert(fromHandle, fromTrade);
        }

        if (success) {
            fromEvent.tradeId = fromTrade.id;
            fromEvent.runId = fromRunId;
            if (StringFind(fromEvent.actionUid, "{TRADE_ID}") >= 0) {
                StringReplace(fromEvent.actionUid, "{TRADE_ID}", IntegerToString(fromTrade.id));
                fromEvent.eventUid = fromEvent.actionUid + "|REQUEST";
            }
        }

        return success;
    }
};

#endif
