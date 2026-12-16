//+------------------------------------------------------------------+
//|                                     ElliotAnalysisCompletion.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_COMPLETION_MQH
#define MSTNG_ELLIOT_ANALYSIS_COMPLETION_MQH

#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotLivePanelController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotBarDiagnostics.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>

/**
 * 分析の終了理由に応じて再試行と処理済み足を管理し、失敗時は補正比較を破棄する。
 */
class ElliotAnalysisCompletion {
public:
    /**
     * 準備中・分析失敗時は描画保留だけを解除し、判定済みの足だけを処理状態に反映する。
     * @return 足の反映と分析後の描画を保留する場合true
     */
    static bool finishBar(const ElliotAnalysisUpdate &fromUpdate, const ElliotUpdateResult fromResult,
            ZigZagElliotStrengthBatch &fromStrengthBatch, const bool fromLiveM1, const bool fromTimerMode,
            ElliotAnalysisSchedule &fromSchedule, ElliotBarProcessingState &fromBars,
            ElliotBarDiagnostics &fromDiagnostics, Logger &fromLogger) {
        if (ElliotUpdateStatus::isAnalysisPending(fromResult)) {
            fromStrengthBatch.finish();

            return true;
        }

        // 未取得・足交代・補正待ちは未処理のまま次回に回す。通常の条件未達は再判定しない。
        if (fromLiveM1 && ElliotUpdateStatus::shouldRetryM1(fromResult)) {
            fromSchedule.requestM1Retry();
        }

        if (fromTimerMode) {
            fromDiagnostics.recordDecision(fromBars.getLastProcessedTime(),
                fromUpdate.endBarTime, fromResult, fromLogger);
        }

        fromBars.finish(fromUpdate.endBarTime, fromResult);

        return false;
    }

    /**
     * 分析に失敗したときは古い補正比較を無効化し、分析未完了の場合にだけ理由を記録する。
     */
    static void handleAnalysisFailure(const ElliotAnalysisUpdate &fromUpdate, const bool fromAnalysisNotReady,
            DrawElliotPanel *fromPanel, Mtf3In3AlertController *fromAlert, Logger &fromLogger) {
        ZigZagElliotLivePanelController::invalidateComparison(fromPanel, fromAlert);
        if (fromAnalysisNotReady) {
            fromLogger.info(fromUpdate.methodName, "Elliott analysis is not ready. retry on next execution.");
            LogUtil::printMethodEnd(fromLogger, fromUpdate.methodName, false);
        }
    }
};

#endif
