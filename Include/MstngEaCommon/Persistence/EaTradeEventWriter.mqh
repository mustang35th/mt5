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
     * 復旧スナップショットの仮IDを確定IDに置換し、時間足別のUIDを再計算する。
     */
    static bool resolveRecoveryUid(const string fromLabel, const TradeEntity &fromTrade, EventEntity &fromEvent) {
        if (fromEvent.eventType != "RECOVERY" || fromTrade.id <= 0) {
            return true;
        }

        int start = StringFind(fromEvent.message, fromLabel + "_EA_RECOVERY_SNAPSHOT_V1");
        if (start < 0) {
            return true;
        }

        string snapshot = StringSubstr(fromEvent.message, start);
        string marker = "|trade_id#1=0|";
        int position = StringFind(snapshot, marker);
        if (position < 0) {
            return true;
        }

        string tradeId = IntegerToString(fromTrade.id);
        string replacement = "|trade_id#" + IntegerToString(StringLen(tradeId)) + "=" + tradeId + "|";
        snapshot = StringSubstr(snapshot, 0, position) + replacement
            + StringSubstr(snapshot, position + StringLen(marker));
        string hash = EaSql::hash(snapshot);
        if (hash == "") {
            return false;
        }

        fromEvent.message = StringSubstr(fromEvent.message, 0, start) + snapshot;
        fromEvent.eventUid = fromLabel + "_EA_RECOVERY_V1|" + fromTrade.contextKey + "|" + tradeId + "|" + hash;

        return true;
    }

    /**
     * 取引単位の連番を取得して同じトランザクション内で明細を追加する。
     */
    static bool insertEvent(const int fromHandle, const string fromEvents, EventEntity &fromEvent) {
        long sequence = 0;
        if (!EaSql::scalar(fromHandle,
                "SELECT COALESCE(MAX(sequence),0)+1 FROM " + fromEvents + " WHERE trade_id="
                + IntegerToString(fromEvent.tradeId), sequence)) {
            return false;
        }

        fromEvent.sequence = sequence;

        return EventDao::insert(fromHandle, fromEvent);
    }

    /**
     * 監査済みの決済約定を再利用し、未登録のときだけ追加する。取引行は更新しない。
     */
    static bool appendClosedDeal(const int fromHandle, const string fromEvents, const long fromRunId,
            const long fromTradeId, const string fromScope, const TradeEntity &fromTrade, EventEntity &fromEvent) {
        EventEntity existing;
        bool found = false;
        bool success = EventDao::load(fromHandle,
            "event_uid=" + EaSql::text(fromScope)
            + " OR deal_scope_key=" + EaSql::text(fromScope), existing, found);
        if (success && found) {
            success = existing.tradeId == fromTradeId && existing.eventType == "DEAL_ADD"
                && existing.eventUid == fromScope && existing.dealScopeKey == fromScope
                && existing.dealTicket == fromEvent.dealTicket
                && existing.positionIdentifier == fromTrade.positionIdentifier;
            if (success) {
                fromEvent = existing;
            }
        } else if (success) {
            fromEvent.id = 0;
            fromEvent.tradeId = fromTradeId;
            fromEvent.runId = fromRunId;
            success = insertEvent(fromHandle, fromEvents, fromEvent);
        }

        return success;
    }

    /**
     * 全約定の監査完了後に未保存マーカーだけを解除する。
     */
    static bool clearAuditMarker(const int fromHandle, const string fromTrades, const long fromTradeId) {
        string sql = "UPDATE " + fromTrades + " SET last_error='' WHERE id="
            + IntegerToString(fromTradeId) + " AND last_error='DEAL_EVENTS_PENDING'";

        return EaSql::execute(fromHandle, sql);
    }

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
