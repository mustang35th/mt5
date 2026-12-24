//+------------------------------------------------------------------+
//|                                           EaClosedTradeQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EACLOSEDTRADEQUERY_MQH
#define MSTNGEACOMMON_PERSISTENCE_EACLOSEDTRADEQUERY_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * 決済済み取引の約定監査対象を時間足ごとのテーブルから主キー順に検索する。
 * 通常監査では明示的な監査待ちと記録のない約定を、全件監査では途中約定も確認する。
 */
template<typename Profile, typename TradeEntity, typename TradeDao>
class EaClosedTradeQuery {
public:
    /**
     * 同じコンテキストで指定IDより後の対象を1件取得する。該当なしは正常終了とする。
     */
    static bool load(const int fromHandle, const string fromContext, const long fromAfterId,
            TradeEntity &fromTrade, bool &fromFound, const bool fromFullAudit, string &fromError) {
        fromFound = false;
        fromError = "";
        if (StringLen(fromContext) == 0 || fromAfterId < 0) {
            fromError = "CLOSED_DEAL_AUDIT_QUERY_INVALID";

            return false;
        }

        string where = buildWhere(fromContext, fromAfterId, fromFullAudit);
        if (!TradeDao::load(fromHandle, where, fromTrade, fromFound)) {
            fromError = "CLOSED_DEAL_AUDIT_READ_FAILED";

            return false;
        }

        return true;
    }

private:
    /**
     * NULLの約定チケットは欠落とみなさず、全件監査ではチケットの条件を付けない。
     */
    static string buildWhere(const string fromContext, const long fromAfterId, const bool fromFullAudit) {
        string where = "context_key=" + EaSql::text(fromContext)
            + " AND status='CLOSED' AND id>" + IntegerToString(fromAfterId);
        if (!fromFullAudit) {
            where += " AND (last_error='DEAL_EVENTS_PENDING'"
                + " OR (entry_deal_ticket IS NOT NULL AND NOT EXISTS ("
                + "SELECT 1 FROM " + Profile::tradeEvents() + " e WHERE e.trade_id=" + Profile::trades() + ".id"
                + " AND e.event_type='DEAL_ADD' AND e.deal_ticket=" + Profile::trades() + ".entry_deal_ticket))"
                + " OR (exit_deal_ticket IS NOT NULL AND NOT EXISTS ("
                + "SELECT 1 FROM " + Profile::tradeEvents() + " e WHERE e.trade_id=" + Profile::trades() + ".id"
                + " AND e.event_type='DEAL_ADD' AND e.deal_ticket=" + Profile::trades() + ".exit_deal_ticket)))";
        }
        where += " ORDER BY id ASC";

        return where;
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EACLOSEDTRADEQUERY_MQH
