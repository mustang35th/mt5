//+------------------------------------------------------------------+
//|                                ZigZagElliotControllerFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_CONTROLLER_FACTORY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_CONTROLLER_FACTORY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版のコントローラーと共有パネルを生成し、初期化途中のリソースも依存順に解放する。
 */
class ZigZagElliotControllerFactory {
public:
    /**
     * チャートと共有するハンドルプールを持つ分析処理を先に初期化する。
     */
    static bool createAnalysisController(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig,
            const bool fromTimerMode, ElliotAnalysisController *&fromAnalysis) {
        fromAnalysis = new ElliotAnalysisController();

        return fromAnalysis != NULL
            && fromAnalysis.initialize(fromMarketContext, fromConfig, fromTimerMode);
    }

    /**
     * アラートの初期化に成功した場合だけテスター進捗を接続する。
     */
    static bool createAlertController(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig,
            ZigZagElliotTesterProgress &fromTesterProgress, Mtf3In3AlertController *&fromAlert) {
        fromAlert = new Mtf3In3AlertController();
        if (fromAlert == NULL || !fromAlert.initialize(fromMarketContext, fromConfig)) {
            return false;
        }

        fromAlert.setTesterProgress(GetPointer(fromTesterProgress));

        return true;
    }

    /**
     * 初期化済みの分析用ハンドルと表示設定をチャートへ渡す。
     */
    static bool createChartController(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig,
            ElliotAnalysisController *fromAnalysis, ElliotChartController *&fromChart) {
        fromChart = new ElliotChartController();

        return fromChart != NULL
            && fromChart.initialize(
                fromMarketContext,
                fromAnalysis.getOscillatorHandlePool(),
                (int)fromConfig.elliotHigherTimeFrameDisplayCount,
                fromConfig.currencyStrengthRankPanelXDistance,
                fromConfig.elliotParentInfoVisible,
                fromConfig.elliotParentDisplayRange
            );
    }

    /**
     * 順位帯の初期化に先立って通貨強弱の取得・表示を準備する。
     */
    static bool createStrengthController(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig,
            CurrencyStrengthGapRequirements &fromRequirements, CurrencyStrengthPairRankController *&fromStrength) {
        fromStrength = new CurrencyStrengthPairRankController();
        if (fromStrength == NULL) {
            return false;
        }

        fromStrength.initialize(fromMarketContext, fromConfig);
        fromRequirements = fromStrength.getGapRequirements();

        return true;
    }

    /**
     * 共有パネルを生成する。描画の保留と接続は初期化イベント側で行う。
     */
    static bool createElliotPanel(DrawElliotPanel *&fromPanel) {
        fromPanel = new DrawElliotPanel(0,
            ElliotPanelObjectName::createPrefix((long)GetMicrosecondCount()));

        if (fromPanel == NULL) {
            return false;
        }

        string widthKey = "";
        if (!Util::isStrategyTester()) {
            widthKey = "Mstng.ZigZagElliot.Wide." + IntegerToString(ChartID());
        }

        fromPanel.enableWidthSwitch(widthKey);

        return true;
    }

    /**
     * アラートとチャートを解放してから、両者の表示に使う共有パネルを解放する。
     */
    static void releaseAlertAndChart(Mtf3In3AlertController *&fromAlert, ElliotChartController *&fromChart,
            DrawElliotPanel *&fromPanel) {
        if (fromAlert != NULL) {
            delete fromAlert;
            fromAlert = NULL;
        }

        if (fromChart != NULL) {
            delete fromChart;
            fromChart = NULL;
        }

        if (fromPanel != NULL) {
            delete fromPanel;
            fromPanel = NULL;
        }
    }

    /**
     * 通貨強弱を解放し、チャートが参照していた分析用ハンドルを最後に解放する。
     */
    static void releaseStrengthAndAnalysis(CurrencyStrengthPairRankController *&fromStrength,
            ElliotAnalysisController *&fromAnalysis) {
        if (fromStrength != NULL) {
            delete fromStrength;
            fromStrength = NULL;
        }

        if (fromAnalysis != NULL) {
            delete fromAnalysis;
            fromAnalysis = NULL;
        }
    }
};

#endif
