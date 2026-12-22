//+------------------------------------------------------------------+
//|                                             EaDealAggregator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EADEALAGGREGATOR_MQH
#define MSTNGEACOMMON_RUNTIME_EADEALAGGREGATOR_MQH

#include <MstngEaCommon\Runtime\EaDealHistory.mqh>

/**
 * ポジション単位で再計算した約定の集計値。
 */
struct EaDealSummary {
    /** 新規数量。 */
    double entryVolume;

    /** 決済数量。 */
    double exitVolume;

    /** 新規金額。 */
    double entryValue;

    /** 決済金額。 */
    double exitValue;

    /** 損益。 */
    double profit;

    /** 手数料。 */
    double commission;

    /** スワップ。 */
    double swap;

    /** その他費用。 */
    double fee;

    /** 最初の新規時刻（ms）。 */
    long firstTime;

    /** 最後の決済時刻（ms）。 */
    long lastTime;

    /** 最初の新規約定。 */
    ulong firstDeal;

    /** 最後の決済約定。 */
    ulong lastDeal;

    /** 最初の新規注文。 */
    ulong initialOrder;

    /** 最後の決済マジック。 */
    ulong lastMagic;

    /** 最後の決済理由。 */
    string lastReason;

    /** 反転約定の有無。 */
    bool unexpectedInOut;
};

/**
 * 取得済みの約定だけを集計する。履歴選択・取引状態の更新・保存は行わない。
 */
class EaDealAggregator {
public:
    /**
     * 数量は売買のみ、損益・費用は全明細を対象に再計算する。
     */
    static void aggregate(const EaDealSnapshot &fromDeals[], EaDealSummary &fromSummary) {
        fromSummary.entryVolume = 0.0;
        fromSummary.exitVolume = 0.0;
        fromSummary.entryValue = 0.0;
        fromSummary.exitValue = 0.0;
        fromSummary.profit = 0.0;
        fromSummary.commission = 0.0;
        fromSummary.swap = 0.0;
        fromSummary.fee = 0.0;
        fromSummary.firstTime = 0;
        fromSummary.lastTime = 0;
        fromSummary.firstDeal = 0;
        fromSummary.lastDeal = 0;
        fromSummary.initialOrder = 0;
        fromSummary.lastMagic = 0;
        fromSummary.lastReason = "";
        fromSummary.unexpectedInOut = false;

        int total = ArraySize(fromDeals);
        for (int i = 0; i < total; i++) {
            ulong ticket = fromDeals[i].ticket;
            fromSummary.profit += fromDeals[i].profit;
            fromSummary.commission += fromDeals[i].commission;
            fromSummary.swap += fromDeals[i].swap;
            fromSummary.fee += fromDeals[i].fee;

            long entry = fromDeals[i].entry;
            long type = fromDeals[i].type;
            if (type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) {
                continue;
            }

            double volume = fromDeals[i].volume;
            double price = fromDeals[i].price;
            long timeMsc = fromDeals[i].timeMsc;
            if (entry == DEAL_ENTRY_IN) {
                fromSummary.entryVolume += volume;
                fromSummary.entryValue += volume * price;
                if (fromSummary.firstTime == 0 || timeMsc < fromSummary.firstTime) {
                    fromSummary.firstTime = timeMsc;
                    fromSummary.firstDeal = ticket;
                    fromSummary.initialOrder = fromDeals[i].orderTicket;
                }
            } else if (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY) {
                fromSummary.exitVolume += volume;
                fromSummary.exitValue += volume * price;
                if (timeMsc >= fromSummary.lastTime) {
                    fromSummary.lastTime = timeMsc;
                    fromSummary.lastDeal = ticket;
                    fromSummary.lastReason = EaDealAggregator::brokerReason(fromDeals[i].reason);
                    fromSummary.lastMagic = fromDeals[i].magic;
                }
            } else if (entry == DEAL_ENTRY_INOUT) {
                // hedgingでは想定外。反転を推測して数量を二重計上しない。
                fromSummary.unexpectedInOut = true;
            }
        }
    }

    /**
     * broker定義のdeal理由を保存用文字列へ変換する。
     */
    static string brokerReason(const long fromReason) {
        string result = EnumToString((ENUM_DEAL_REASON)fromReason);
        StringReplace(result, "DEAL_REASON_", "");

        return result;
    }
};

#endif
