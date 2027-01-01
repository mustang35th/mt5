//+------------------------------------------------------------------+
//|                      CurrencyStrengthTrendContinuationPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_TREND_CONTINUATION_POLICY_MQH
#define MSTNG_CURRENCY_STRENGTH_TREND_CONTINUATION_POLICY_MQH

#include <Mstng\Common\M5BarInterval.mqh>

/**
 * 継続率の集計期間と成立条件を、履歴取得・判定・参考表示で共有する。
 */
class CurrencyStrengthTrendContinuationPolicy {
public:
    /**
     * 継続率の集計時間数を返す。
     */
    static int hours() { return 3; }

    /**
     * 現在枠を含む集計枠数。連続秒数だけに使う過去の境界枠を含めない。
     */
    static int evaluationCount() { return hours() * 3600 / M5_BAR_SECONDS; }

    /**
     * 順位差の平均を比較する1区間の枠数を返す。
     */
    static int averageCount() { return 6; }

    /**
     * 全枠が有効な場合に、方向一致率80%以上かつ連続30分以上を要求する。
     */
    static bool qualifies(const int fromMatched, const int fromSeconds) {
        return fromMatched * 100 >= evaluationCount() * 80 && fromSeconds >= 30 * 60;
    }

    /**
     * 順位差の平均が0.5以上変化した方向を整数演算で返す。
     */
    static int gapDirection(const int fromTotalChange) {
        if (fromTotalChange * 2 >= averageCount()) {
            return 1;
        }

        if (fromTotalChange * 2 <= -averageCount()) {
            return -1;
        }

        return 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_TREND_CONTINUATION_POLICY_MQH
