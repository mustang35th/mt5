//+------------------------------------------------------------------+
//|                                ZigZagElliotHistoryNavigation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_HISTORY_NAVIGATION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_HISTORY_NAVIGATION_MQH

/**
 * 保存履歴で選んだ足を画面左端から約6割の位置へ移す。
 */
class ZigZagElliotHistoryNavigation {
public:
    /**
     * 価格履歴が準備できたチャートを移動する。再描画と再試行は呼び出し側で扱う。
     */
    static bool move(
        const long fromChartId,
        const string fromSymbol,
        const ENUM_TIMEFRAMES fromTimeFrame,
        const int fromBarIndex
    ) {
        int totalBars = Bars(fromSymbol, fromTimeFrame);
        int visibleBars = (int)ChartGetInteger(fromChartId, CHART_WIDTH_IN_BARS);
        if (totalBars <= 0 || visibleBars <= 0) {
            return false;
        }

        int firstVisible = MathMin(totalBars - 1, fromBarIndex + (int)(visibleBars * 0.6));

        return ChartSetInteger(fromChartId, CHART_AUTOSCROLL, false)
            && ChartNavigate(fromChartId, CHART_BEGIN, totalBars - 1 - firstVisible);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_HISTORY_NAVIGATION_MQH
