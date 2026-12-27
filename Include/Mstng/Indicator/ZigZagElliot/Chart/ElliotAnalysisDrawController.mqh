//+------------------------------------------------------------------+
//|                                 ElliotAnalysisDrawController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_DRAW_CONTROLLER_MQH
#define MSTNG_ELLIOT_ANALYSIS_DRAW_CONTROLLER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotLivePanelController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 分析後に波動を描画し、同じ分析時点のJPY換算情報で固定パネルを更新する。
 */
class ElliotAnalysisDrawController {
public:
    /**
     * 分析後の換算値を一度だけ固定し、補正判定を待たない場合はその場で描画する。
     */
    static void drawAnalyzedWaves(ElliotAll *fromElliotAll, const string fromSymbol,
            JpyPipConversion &fromConversion, ElliotChartController *fromChart, const bool fromReused = false,
            const bool fromDrawAfterDecision = false) {
        JpyPipConversionCapture::capture(fromSymbol, fromConversion);

        if (!fromDrawAfterDecision && fromChart != NULL) {
            fromChart.drawAll(fromElliotAll, fromReused);
        }
    }

    /**
     * DBラベルの更新後に固定表示を復元し、保存表示を維持したまま描画保留を解除する。
     */
    static void restorePanels(ZigZagElliotSavedDisplays &fromDisplays, ZigZagElliotStrengthBatch &fromStrengthBatch,
            DrawElliotPanel *fromPanel, Mtf3In3AlertController *fromAlerts,
            ElliotAnalysisController *fromAnalysis, CurrencyStrengthPairRankController *fromStrength,
            const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const JpyPipConversion &fromConversion) {
        fromDisplays.restoreAnalysisLayers(fromStrength, fromPanel);
        updateElliotPanelLive(fromPanel, fromAlerts, fromAnalysis, fromStrength, fromConfig, fromTimeFrame, fromConversion);
        if (fromPanel != NULL && fromPanel.isSavedMode()) {
            fromPanel.draw();
        }

        fromStrengthBatch.finish(!Util::isStrategyTester());
    }

private:
    /**
     * 計算済みの最新値をパネルの現在用キャッシュへ渡す。保存表示は変更しない。
     */
    static void updateElliotPanelLive(DrawElliotPanel *fromPanel, Mtf3In3AlertController *fromAlerts,
            ElliotAnalysisController *fromAnalysis, CurrencyStrengthPairRankController *fromStrength,
            const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const JpyPipConversion &fromConversion) {
        if (fromPanel == NULL || fromAnalysis == NULL
                || fromStrength == NULL) {
            return;
        }

        ZigZagElliotLivePanelController::update(fromPanel, fromAlerts,
            fromAnalysis.getElliotAll(), fromConfig, fromTimeFrame, fromConversion);
    }
};

#endif
