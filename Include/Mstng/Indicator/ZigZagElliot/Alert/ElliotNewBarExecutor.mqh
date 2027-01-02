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
 * 新規足のCSV出力とアラート実行をまとめ、補正待ちと通知回数の復元待ちを区別する。
 */
class ElliotNewBarExecutor {
public:
    /**
     * 判定可能な新規足だけを対象に、テスターのCSV出力後にアラートを実行する。
     * M1・M5の補正待ちは前倒し、M5・H1の復元待ちは同じ足の間だけ通常周期で再試行する。
     */
    static ElliotUpdateResult processNewBar(ElliotAll *fromElliotAll, const string fromMethod,
            const bool fromRetryCorrection, const bool fromTimerMode, Logger &fromLogger,
            ElliotAnalysisController *fromAnalysis, Mtf3In3AlertController *fromAlert,
            ElliotChartController *fromChart, const JpyPipConversion &fromConversion) {
        if (!fromTimerMode) {
            fromAnalysis.writeCsv();
        }

        fromLogger.debug(fromMethod, "exec EA!!!");
        ElliotUpdateResult result = executeNewBarAlert(fromElliotAll, fromAlert, fromChart, fromConversion);
        if (result == updateCorrectionWaiting && !fromRetryCorrection) {
            return updateNewBar;
        }

        return result;
    }

private:
    /**
     * 新しい足のアラートを実行し、同じ判定結果をM1・M5背景へ反映する。
     * @return 判定結果に応じた完了または待機状態。
     */
    static ElliotUpdateResult executeNewBarAlert(ElliotAll *fromElliotAll, Mtf3In3AlertController *fromAlert,
            ElliotChartController *fromChart, const JpyPipConversion &fromConversion) {
        if (fromAlert == NULL) {
            return updateNewBar;
        }

        bool showEntryBackground = fromChart != NULL && fromChart.isEntryBackgroundEnabled();
        fromAlert.setPanelJpyConversion(fromConversion);
        ZigZagElliotAlertExecutionResult execution =
            fromAlert.executeWithResult(fromElliotAll, showEntryBackground);
        if (execution.barChanged) {
            return updateRetry;
        }

        if (execution.signalRestorePending) {
            return updateSignalRestoreWaiting;
        }

        if (showEntryBackground && fromElliotAll != NULL && fromElliotAll.elliotCurrent != NULL) {
            fromChart.updateEntryBackground(fromElliotAll.elliotCurrent.currentOhlcBarTime, execution.background);
        }

        if (execution.correctionPending) {
            return updateCorrectionWaiting;
        }

        return updateNewBar;
    }
};

#endif
