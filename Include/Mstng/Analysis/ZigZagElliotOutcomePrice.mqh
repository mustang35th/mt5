//+------------------------------------------------------------------+
//|                                     ZigZagElliotOutcomePrice.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_ZIGZAG_ELLIOT_OUTCOME_PRICE_MQH
#define MSTNG_ANALYSIS_ZIGZAG_ELLIOT_OUTCOME_PRICE_MQH

/**
 * エントリー評価とH1推移研究の価格検査と、1バー分の有利・不利値幅の計算を行う。
 */
class ZigZagElliotOutcomePrice {
public:
    /**
     * 正の有限値か判定する。H1研究では未取得を表すEMPTY_VALUEも除外する。
     */
    static bool isPositiveNumber(const double fromValue, const bool fromRejectEmpty) {
        return MathIsValidNumber(fromValue) && fromValue > 0.0 && (!fromRejectEmpty || fromValue != EMPTY_VALUE);
    }

    /**
     * 四本値が有効で、始値と終値が安値から高値の範囲内か判定する。
     */
    static bool isOhlcValid(const double fromOpen, const double fromHigh, const double fromLow,
            const double fromClose, const bool fromRejectEmpty) {
        if (!isPositiveNumber(fromOpen, fromRejectEmpty) || !isPositiveNumber(fromHigh, fromRejectEmpty)
                || !isPositiveNumber(fromLow, fromRejectEmpty) || !isPositiveNumber(fromClose, fromRejectEmpty)) {
            return false;
        }

        return fromHigh >= fromLow && fromHigh >= fromOpen && fromHigh >= fromClose
            && fromLow <= fromOpen && fromLow <= fromClose;
    }

    /**
     * 1バーの有利側価格差を取得する。
     *
     * @param fromIsBuy BUYの場合true。
     * @param fromEntryPrice エントリー価格。
     * @param fromHighPrice 売買側の高値。
     * @param fromLowPrice 売買側の安値。
     * @return 0以上の有利側価格差。
     */
    static double getFavorablePriceDifference(
        const bool fromIsBuy,
        const double fromEntryPrice,
        const double fromHighPrice,
        const double fromLowPrice
    ) {
        double difference = fromEntryPrice - fromLowPrice;

        if (fromIsBuy) {
            difference = fromHighPrice - fromEntryPrice;
        }

        return MathMax(0.0, difference);
    }

    /**
     * 1バーの不利側価格差を取得する。
     *
     * @param fromIsBuy BUYの場合true。
     * @param fromEntryPrice エントリー価格。
     * @param fromHighPrice 売買側の高値。
     * @param fromLowPrice 売買側の安値。
     * @return 0以上の不利側価格差。
     */
    static double getAdversePriceDifference(
        const bool fromIsBuy,
        const double fromEntryPrice,
        const double fromHighPrice,
        const double fromLowPrice
    ) {
        double difference = fromHighPrice - fromEntryPrice;

        if (fromIsBuy) {
            difference = fromEntryPrice - fromLowPrice;
        }

        return MathMax(0.0, difference);
    }
};

#endif // MSTNG_ANALYSIS_ZIGZAG_ELLIOT_OUTCOME_PRICE_MQH
