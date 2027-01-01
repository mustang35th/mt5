//+------------------------------------------------------------------+
//|                            CurrencyStrengthRankLabelPosition.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LABEL_POSITION_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LABEL_POSITION_MQH

/**
 * 最新順位ラベルのピクセル位置をチャート時刻に変換する。
 */
class CurrencyStrengthRankLabelPosition {
public:
    /**
     * 座標を変換できない場合は表示ごとの予備の足数を使う。
     */
    static datetime resolve(
        const int fromSubWindow,
        const datetime fromBarTime,
        const double fromDisplayPosition,
        const int fromPixelOffset,
        const int fromFallbackBars,
        bool &fromPositionResolved
    ) {
        fromPositionResolved = false;
        int barX = 0;
        int barY = 0;

        if (ChartTimePriceToXY(
            ChartID(),
            fromSubWindow,
            fromBarTime,
            fromDisplayPosition,
            barX,
            barY
        )) {
            int resolvedSubWindow = -1;
            datetime resolvedTime = 0;
            double resolvedPosition = 0.0;

            if (ChartXYToTimePrice(
                ChartID(),
                barX + fromPixelOffset,
                barY,
                resolvedSubWindow,
                resolvedTime,
                resolvedPosition
            ) && resolvedSubWindow == fromSubWindow
                    && resolvedTime > fromBarTime) {
                fromPositionResolved = true;

                return resolvedTime;
            }
        }

        int periodSeconds = PeriodSeconds(_Period);

        if (periodSeconds <= 0) {
            periodSeconds = 60;
        }

        return fromBarTime + (periodSeconds * fromFallbackBars);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LABEL_POSITION_MQH
