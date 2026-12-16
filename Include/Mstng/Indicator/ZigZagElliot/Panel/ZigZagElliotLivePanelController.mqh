//+------------------------------------------------------------------+
//|                              ZigZagElliotLivePanelController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIVE_PANEL_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIVE_PANEL_CONTROLLER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotLivePanelBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版の波動パネルに現在の分析と判定時の補正比較を反映する。
 * 保存表示の選択や描画順は変更せず、渡された分析時点の値だけを使用する。
 */
class ZigZagElliotLivePanelController {
public:
    /**
     * 現在用データを構築できた場合に限り、比較データと現在値を順番に更新する。
     */
    static void update(DrawElliotPanel *fromPanel, Mtf3In3AlertController *fromAlerts, ElliotAll *fromAnalysis,
            const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const JpyPipConversion &fromConversion) {
        if (fromPanel == NULL || fromAnalysis == NULL) {
            return;
        }

        ElliotPanelData data;
        if (!ZigZagElliotLivePanelBuilder::build(fromAnalysis, fromAnalysis.currencyStrengthExecutionInfo,
                fromConfig, fromTimeFrame, fromConversion, data)) {
            return;
        }

        ElliotPanelComparisonData comparison;
        if (fromAlerts != NULL) {
            fromAlerts.copyPanelComparison(fromAnalysis, comparison);
        }

        fromPanel.updateLiveComparison(comparison);
        fromPanel.updateLive(data);
    }

    /**
     * 分析失敗時にアラート側と現在パネル側の比較をそれぞれ解除する。
     */
    static void invalidateComparison(DrawElliotPanel *fromPanel, Mtf3In3AlertController *fromAlerts) {
        if (fromAlerts != NULL) {
            fromAlerts.clearPanelComparison();
        }

        if (fromPanel != NULL) {
            ElliotPanelComparisonData comparison;
            comparison.reason = "通常の波動分析が完了していないため、比較表示を解除しました。";
            fromPanel.updateLiveComparison(comparison);
            fromPanel.draw();
        }
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIVE_PANEL_CONTROLLER_MQH
