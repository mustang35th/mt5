//+------------------------------------------------------------------+
//|                               ZigZagElliotMonitorAutoDisplay.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_AUTO_DISPLAY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_AUTO_DISPLAY_MQH

#include <Mstng\Indicator\ZigZagElliotMonitor\Chart\ZigZagElliotMonitorChartManager.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorSelection.mqh>

/**
 * 全件確認後の候補選定と、起動直前の再確認・表示結果の記録を行う。
 */
class ZigZagElliotMonitorAutoDisplay {
public:
    /**
     * 自動表示を進め、一覧に出す選定メッセージが変化した場合trueを返す。
     */
    static bool update(CArrayObj &fromStates, ZigZagElliotMonitorSelection &fromSelection,
            ZigZagElliotMonitorEvaluator &fromEvaluator, ZigZagElliotMonitorChartManager &fromCharts,
            const bool fromAutoOpen) {
        string previous = fromSelection.message;
        int selectedIndex = fromSelection.select(fromStates, fromEvaluator, fromAutoOpen);
        if (selectedIndex < 0) {
            return previous != fromSelection.message;
        }

        ZigZagElliotMonitorSymbolState *selected = fromStates.At(selectedIndex);
        ENUM_ZIGZAG_MONITOR_CHART_STATUS status = ZIGZAG_MONITOR_CHART_RECHECK_FAILED;
        if (fromEvaluator.prepareAutoDisplay(*selected, fromSelection.barTime)) {
            status = fromCharts.openEntry(selected.symbolName, selected.result);
            selected.chartStatus.set(status, "優先 ");
            fromSelection.recordDisplay(selected.canonicalSymbolName, status);
        } else {
            selected.chartStatus.set(status);
        }

        fromSelection.message += " ・ " + ZigZagElliotMonitorChartStatus::label(status);
        selected.displayDirty = true;

        return previous != fromSelection.message;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_AUTO_DISPLAY_MQH
