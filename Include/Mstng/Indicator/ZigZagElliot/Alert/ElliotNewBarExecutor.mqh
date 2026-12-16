//+------------------------------------------------------------------+
//|                                         ElliotNewBarExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_NEW_BAR_EXECUTOR_MQH
#define MSTNG_ELLIOT_NEW_BAR_EXECUTOR_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotAlertExecutionResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 新規足のCSV出力とアラート実行をまとめ、通常チャートのM1だけ補正待ちを返す。
 */
class ElliotNewBarExecutor {
public:
    /**
     * 判定可能な新規足だけを対象に、テスターのCSV出力後にアラートを実行する。
     * LIVEのM1で補正が未準備の場合だけ同じ足の再判定を許可する。
     */
    static ElliotUpdateResult processNewBar(ElliotAll *fromElliotAll, const string fromMethod,
            const bool fromLiveM1, const bool fromTimerMode, Logger &fromLogger,
            ElliotAnalysisController *fromAnalysis, Mtf3In3AlertController *fromAlert,
            ElliotChartController *fromChart, const JpyPipConversion &fromConversion) {
        if (!fromTimerMode) {
            fromAnalysis.writeCsv();
        }

        fromLogger.debug(fromMethod, "exec EA!!!");
        bool correctionPending = executeNewBarAlert(fromElliotAll, fromAlert, fromChart, fromConversion);
        if (fromLiveM1 && correctionPending) {
            return updateCorrectionWaiting;
        }

        return updateNewBar;
    }

private:
    /**
     * 新しい足のアラートを実行し、同じ判定結果をM1・M5背景へ反映する。
     * @return 今回の補正分析が準備待ちの場合true。
     */
    static bool executeNewBarAlert(ElliotAll *fromElliotAll, Mtf3In3AlertController *fromAlert,
            ElliotChartController *fromChart, const JpyPipConversion &fromConversion) {
        if (fromAlert == NULL) {
            return false;
        }

        bool showEntryBackground = fromChart != NULL && fromChart.isEntryBackgroundEnabled();
        fromAlert.setPanelJpyConversion(fromConversion);
        ZigZagElliotAlertExecutionResult execution =
            fromAlert.executeWithResult(fromElliotAll, showEntryBackground);
        if (showEntryBackground && fromElliotAll != NULL && fromElliotAll.elliotCurrent != NULL) {
            fromChart.updateEntryBackground(fromElliotAll.elliotCurrent.currentOhlcBarTime, execution.background);
        }

        return execution.correctionPending;
    }
};

#endif
