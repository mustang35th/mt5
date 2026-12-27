//+------------------------------------------------------------------+
//|                                 ElliotAnalysisDrawController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_DRAW_CONTROLLER_MQH
#define MSTNG_ELLIOT_ANALYSIS_DRAW_CONTROLLER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Common\MarketContext.mqh>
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
     * 判定足の元波動を上書きから保護してから、チャートに比較用の参照を渡す。
     * 判定中に足が変わった場合はパネル用の比較も採用しない。
     */
    static void applyDecisionCorrection(const MarketContext &fromMarket, const datetime fromBarTime,
            ElliotAnalysisController *fromAnalysis, Mtf3In3AlertController *fromAlerts, ElliotChartController *fromChart) {
        if (fromAnalysis == NULL || fromAlerts == NULL || fromChart == NULL) {
            return;
        }

        ElliotAll *original = fromAnalysis.getElliotAll();
        string label = "";
        ElliotAll *corrected = fromAlerts.getChartCorrection(original, label);
        if (corrected == NULL) {
            return;
        }

        if (iTime(fromMarket.symbolName, fromMarket.timeFrame, 0) != fromBarTime) {
            fromAlerts.clearPanelComparison();

            return;
        }

        fromAnalysis.retainJudgmentOriginal();
        fromChart.beginCorrection(original, corrected, label);
    }

    /**
     * 描画側の参照を先に外し、判定時の元波動を解放してから必要時だけ通常波動を描く。
     * @param fromKeepBarTime 維持する足の開始時刻。0なら足に関係なく解除する。
     * @return 有効な補正を解除した場合true。
     */
    static bool releaseCorrection(ElliotAnalysisController *fromAnalysis, ElliotChartController *fromChart,
            const bool fromRestore, const datetime fromKeepBarTime) {
        if (fromChart == NULL) {
            return false;
        }

        datetime barTime = fromChart.correctionBarTime();
        if (barTime == 0 || barTime == fromKeepBarTime) {
            return false;
        }

        fromChart.clearCorrection();
        if (fromAnalysis != NULL) {
            fromAnalysis.releaseJudgmentOriginal();
            if (fromRestore) {
                fromChart.drawAll(fromAnalysis.getElliotAll());
            }
        }

        return true;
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
