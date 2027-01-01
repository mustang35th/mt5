//+------------------------------------------------------------------+
//|                             CurrencyStrengthRankLabelCleanup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LABEL_CLEANUP_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LABEL_CLEANUP_MQH

#include <Mstng\Constant\Constant.mqh>

/**
 * 順位履歴のサブウィンドウに残ったラベルを種類ごとに取り除く。
 */
class CurrencyStrengthRankLabelCleanup {
public:
    /**
     * 全通貨用と通貨ペア用の削除対象を分け、失敗しても残りの削除を試みる。
     */
    static bool clear(const long fromChartId, const int fromWindow, const bool fromAllRanks) {
        if (fromWindow <= 0) {
            return false;
        }

        bool succeeded = true;
        if (fromAllRanks) {
            succeeded = remove(fromChartId, fromWindow, "AllLatest_", OBJ_TEXT);
            succeeded = remove(fromChartId, fromWindow, "AllRankSummary_", OBJ_LABEL) && succeeded;
        } else {
            succeeded = remove(fromChartId, fromWindow, "LatestBase_", OBJ_TEXT);
            succeeded = remove(fromChartId, fromWindow, "LatestQuote_", OBJ_TEXT) && succeeded;
            succeeded = remove(fromChartId, fromWindow, "RankAlignment_", OBJ_LABEL) && succeeded;
            succeeded = remove(fromChartId, fromWindow, "RankSignal_", OBJ_LABEL) && succeeded;
        }

        succeeded = remove(fromChartId, fromWindow, "RankPeriod_", OBJ_LABEL) && succeeded;
        succeeded = remove(fromChartId, fromWindow, "RankSource_", OBJ_LABEL) && succeeded;

        string reload = "RankReload_";
        if (fromAllRanks) {
            reload += "AllRank_";
        }

        return remove(fromChartId, fromWindow, reload, OBJ_BUTTON) && succeeded;
    }

private:
    /**
     * 指定ウィンドウ内の対象種別だけを削除する。
     */
    static bool remove(const long fromChartId, const int fromWindow, const string fromSuffix,
            const ENUM_OBJECT fromType) {
        string prefix = Constant::PREFIX_FIXED + "CurrencyStrength" + fromSuffix;

        return ObjectsDeleteAll(fromChartId, prefix, fromWindow, fromType) >= 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LABEL_CLEANUP_MQH
