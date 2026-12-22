//+------------------------------------------------------------------+
//|                                           EaTradeEventWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EATRADEEVENTWRITER_MQH
#define MSTNGEACOMMON_PERSISTENCE_EATRADEEVENTWRITER_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * 保存中の同一トランザクションでイベント重複を照合し、必要な場合のみ取引行を更新する。
 */
template<typename TradeEntity, typename EventEntity, typename TradeDao, typename EventDao>
class EaTradeEventWriter {
public:
    /**
     * リースなしでの新規送信要求を拒否し、取消不能な既存記録の再保存だけを許可する。
     */
    static bool permits(const string fromType, const bool fromRequireLease, const bool fromReplayQueuedRequest) {
        if (!fromRequireLease && (fromType == "ENTRY_REQUEST"
                || fromType == "SL_MODIFY_REQUEST" || fromType == "EXIT_REQUEST")) {
            return fromReplayQueuedRequest && fromType != "ENTRY_REQUEST";
        }

        return true;
    }

    /**
     * 同一UIDは現在の取引を読戻す。新規イベントなら保存候補を更新して呼出側で明細を追加する。
     */
    static bool prepare(const int fromHandle, const long fromRunId, const string fromContext,
            TradeEntity &fromTrade, EventEntity &fromEvent, bool &fromInsert) {
        fromInsert = false;
        EventEntity existingEvent;
        bool found = false;
        if (!EventDao::load(fromHandle, "event_uid=" + EaSql::text(fromEvent.eventUid), existingEvent, found)) {
            return false;
        }

        if (found) {
            bool tradeFound = false;
            if ((fromTrade.id != 0 && existingEvent.tradeId != fromTrade.id)
                    || !TradeDao::load(fromHandle, "id=" + IntegerToString(existingEvent.tradeId), fromTrade, tradeFound)
                    || !tradeFound || fromTrade.contextKey != fromContext) {
                return false;
            }

            fromEvent = existingEvent;

            return true;
        }

        if (fromTrade.id == 0) {
            if (fromTrade.origin != "RECOVERED") {
                return false;
            }

            fromTrade.createdRunId = fromRunId;
            if (!TradeDao::insert(fromHandle, fromTrade)) {
                return false;
            }
        } else {
            TradeEntity previous;
            bool tradeFound = false;
            if (!TradeDao::load(fromHandle, "id=" + IntegerToString(fromTrade.id), previous, tradeFound)
                    || !tradeFound || previous.contextKey != fromTrade.contextKey
                    || (previous.status == "CLOSED" && fromTrade.status != "CLOSED")) {
                return false;
            }

            if (!TradeDao::update(fromHandle, fromTrade)) {
                return false;
            }
        }

        fromEvent.tradeId = fromTrade.id;
        fromEvent.runId = fromRunId;
        fromInsert = true;

        return true;
    }
};

#endif
