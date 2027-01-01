//+------------------------------------------------------------------+
//|                               CurrencyStrengthRankPeriodUtil.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_PERIOD_UTIL_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_PERIOD_UTIL_MQH

/**
 * 各インジケーターの入力列挙値を維持して期間名を統一する。
 */
class CurrencyStrengthRankPeriodUtil {
public:
    /**
     * ログとプロット用の期間名を返す。
     */
    static string label(const bool fromMediumShort) {
        if (fromMediumShort) {
            return "Medium-Short";
        }

        return "Long-Medium";
    }

    /**
     * パネル用の日本語期間名を返す。
     */
    static string displayLabel(const bool fromMediumShort) {
        if (fromMediumShort) {
            return "中短期";
        }

        return "長中期";
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_PERIOD_UTIL_MQH
