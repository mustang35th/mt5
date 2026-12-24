//+------------------------------------------------------------------+
//|                                                 EaTradeQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_TRADE_QUERY_MQH
#define MSTNG_EA_TRADE_QUERY_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * 取引と約定イベントの読込条件を全時間足で統一する。
 * 対象テーブルと読込先の型は各DAOが決定する。
 */
class EaTradeQuery {
public:
    /**
     * 現在の取引コンテキストで復旧対象となる状態に絞る。
     */
    static string active(const string fromContext) {
        return "context_key=" + EaSql::text(fromContext)
            + " AND status IN ('OPEN_PENDING','OPEN_PARTIAL','OPEN',"
            + "'CLOSE_PENDING','CLOSE_PARTIAL','RECOVERY_REQUIRED')";
    }

    /**
     * 遅れて届いた約定と同じコンテキスト・ポジションの決済済み取引に絞る。
     */
    static string closedByPosition(const string fromContext, const string fromPositionIdentifier) {
        return "context_key=" + EaSql::text(fromContext) + " AND status='CLOSED'"
            + " AND position_identifier=" + EaSql::text(fromPositionIdentifier);
    }

    /**
     * 操作IDとイベント種別が一致する行に絞る。
     */
    static string eventByAction(const string fromActionUid, const string fromEventType) {
        return "action_uid=" + EaSql::text(fromActionUid)
            + " AND event_type=" + EaSql::text(fromEventType);
    }

    /**
     * 同じ取引・種別のイベントを最新の連番から読む。
     */
    static string latestEvent(const long fromTradeId, const string fromEventType) {
        return "trade_id=" + IntegerToString(fromTradeId)
            + " AND event_type=" + EaSql::text(fromEventType)
            + " ORDER BY sequence DESC";
    }
};

#endif // MSTNG_EA_TRADE_QUERY_MQH
