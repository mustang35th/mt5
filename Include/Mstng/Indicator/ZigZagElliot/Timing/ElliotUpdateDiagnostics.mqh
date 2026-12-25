//+------------------------------------------------------------------+
//|                                      ElliotUpdateDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_UPDATE_DIAGNOSTICS_MQH
#define MSTNG_ELLIOT_UPDATE_DIAGNOSTICS_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotHistoryReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotBarDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotTimingDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * LIVEのOnCalculateで受け取った足数と今回の対象足。時系列配列は複製せず別途参照する。
 */
struct ElliotLiveCalculation {
    /** 現在の足数。 */
    int ratesTotal;

    /** 前回の計算済み本数。 */
    int prevCalculated;

    /** 今回の最新足の開始時刻。 */
    datetime barTime;

    /** 表示中のチャート時間足。 */
    ENUM_TIMEFRAMES timeFrame;
};

/**
 * 通常版の分析時間・テスター進捗・タイマー診断の記録と出力を管理する。
 */
class ElliotUpdateDiagnostics {
public:
    /**
     * LIVEの価格更新で未処理足とM1の初検出を記録する。処理済み時刻は更新しない。
     */
    static void recordLiveCalculation(const ElliotLiveCalculation &fromCalculation,
            const datetime &fromTimes[], const long &fromVolumes[], ElliotBarProcessingState &fromState,
            ZigZagElliotEventTiming &fromTiming, ElliotBarDiagnostics &fromBars, Logger &fromLogger) {
        if (fromCalculation.timeFrame == PERIOD_M1) {
            fromBars.observeM1(fromCalculation.barTime);
        }

        datetime processed = fromState.getLastProcessedTime();
        fromTiming.recordCalculation(fromCalculation.ratesTotal, fromCalculation.prevCalculated,
            fromCalculation.barTime, fromTimes, fromVolumes, processed);
        fromBars.observe(processed, fromCalculation.barTime, fromTiming.getPendingBars(),
            fromTimes, fromCalculation.prevCalculated, fromLogger);
    }

    /**
     * イベント本体の終了時刻を先に確定し、診断ログの出力時間だけを別区間に記録する。
     */
    static void completeEventTiming(const ZigZagElliotEventType fromType, const ulong fromStarted,
            const bool fromTimerMode, const bool fromNormalTimer, ZigZagElliotEventTiming &fromTiming,
            Logger &fromLogger, const string fromMethod) {
        if (!fromTimerMode) {
            return;
        }

        ulong ended = GetMicrosecondCount();
        bool normalTimer = fromType == elliotTimerEvent && fromNormalTimer;
        fromTiming.record(fromType, fromStarted, ended, normalTimer);
        string detail = fromTiming.takeLog(ended);
        if (detail != "") {
            fromLogger.info(fromMethod, detail);
            fromTiming.recordDiagnostic(ended, GetMicrosecondCount());
        }
    }

    /**
     * 更新処理の所要時間と終了状態をチャートへ通知する。
     * 通知後の統計・ラベル更新時間は計測に含めない。
     *
     * @param fromUpdate 実行元と計測開始時刻を含む今回の分析情報
     * @param fromResult 分析更新の終了理由
     * @return テスターに通知する待機・失敗理由。成功時は空文字列。
     */
    static string recordUpdateProcessingTime(const ElliotAnalysisUpdate &fromUpdate,
            const ElliotUpdateResult fromResult, ZigZagElliotTimingDiagnostics &fromDiagnostics,
            UpdateTimingStats &fromStats, ElliotChartController *fromChart, ElliotBarDiagnostics &fromBars) {
        ulong elapsedMicroseconds = GetMicrosecondCount() - fromUpdate.started;
        bool succeeded = ElliotUpdateStatus::isSuccess(fromResult);
        string state = ElliotUpdateStatus::getText(fromResult);
        if (fromResult == updateRankExpired && fromUpdate.source != analysisTester) {
            state = fromBars.getExpiryText(fromUpdate.endBarTime);
        }

        if (fromUpdate.source != analysisTester) {
            fromDiagnostics.recordAttempt(fromUpdate.source, fromResult, elapsedMicroseconds);
            fromStats.finishAttempt(
                GetTickCount64(), elapsedMicroseconds, succeeded, state);
        }

        if (fromChart != NULL) {
            fromChart.recordProcessingTime(processingAnalysis, elapsedMicroseconds, succeeded, state);
        }

        string reason = state;
        if (succeeded) {
            reason = "";
        }

        return reason;
    }

    /**
     * 既存イベントの終了状態をINFOへ出力する。待機状態は表示だけで判定を変更しない。
     */
    static void logTesterProgress(const string fromReason, const bool fromTimerMode,
            ElliotHistoryReadiness &fromHistory, const ZigZagElliotConfig &fromConfig,
            CurrencyStrengthPairRankController *fromStrength, ZigZagElliotTesterProgress &fromProgress,
            ElliotBarProcessingState &fromBars, Logger &fromLogger) {
        if (fromTimerMode) {
            return;
        }

        bool warmingUp = fromHistory.isWarmingUp();
        bool ranksMissing = ZigZagElliotTesterProgress::needsRankStatus(fromReason, warmingUp,
                fromConfig.currencyStrengthEnabled, fromConfig.currencyStrengthEntryFilterEnabled)
            && fromStrength != NULL && !fromStrength.hasExactEntryRanks();
        string reason = ZigZagElliotTesterProgress::resolveReason(fromReason, ranksMissing);
        string message = fromProgress.update(GetTickCount64(), TimeCurrent(),
            fromBars.getLastProcessedTime(), warmingUp, reason, fromHistory.getProgressDetails());
        if (message != "") {
            fromLogger.info(__FUNCTION__, message);
        }
    }

    /**
     * 今回の計測を確定してから、定期ログと遅延ログを順に出力する。
     */
    static void flushTimerDiagnostics(const ulong fromEndTick, const bool fromTimerMode,
            ZigZagElliotTimingDiagnostics &fromDiagnostics, UpdateTimingStats &fromStats,
            ElliotChartController *fromChart, Logger &fromLogger) {
        logTimingDiagnostics(fromEndTick, fromTimerMode, fromDiagnostics, fromStats, fromChart, fromLogger);
        fromChart.flushSlowOperationDiagnostics();
    }

private:
    /**
     * 完了Timerの診断を最大60秒に1回だけINFOへ記録する。
     * gapは通常のタイマー待ち・診断ログ出力なども含み、純粋な他処理待ちとは区別する。
     *
     * @param fromCurrentTick 今回Timerの計測終了時刻
     */
    static void logTimingDiagnostics(const ulong fromCurrentTick, const bool fromTimerMode,
            ZigZagElliotTimingDiagnostics &fromDiagnostics, UpdateTimingStats &fromStats,
            ElliotChartController *fromChart, Logger &fromLogger) {
        if (!fromDiagnostics.isDue(fromCurrentTick, fromTimerMode)) {
            return;
        }

        ulong logStartMicroseconds = fromChart.startSlowOperation();
        fromLogger.info(__FUNCTION__, fromDiagnostics.takeLog(fromCurrentTick, fromStats, ChartID()) + DrawWorkload::takeLog());
        fromChart.completeSlowOperation(stageLogOutput, logStartMicroseconds);
    }
};

#endif
