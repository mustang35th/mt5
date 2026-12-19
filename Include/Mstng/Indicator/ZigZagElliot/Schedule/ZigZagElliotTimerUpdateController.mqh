//+------------------------------------------------------------------+
//|                            ZigZagElliotTimerUpdateController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_TIMER_UPDATE_CONTROLLER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_TIMER_UPDATE_CONTROLLER_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartEventController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>

/**
 * タイマーの実行対象確定、補助表示・状態表示、描画と計測の確定を担当し、分析の実行判定は呼び出し元に残す。
 */
class ZigZagElliotTimerUpdateController {
public:
    /**
     * 今回の更新対象を確定し、通常更新がある場合だけ復旧前の状態を記録する。
     */
    static bool prepareTimerTasks(const ulong fromEntryTick, ElliotTimerTasks &fromTasks,
            ElliotChartRedrawSchedule &fromRedraw, const bool fromBatching, bool &fromNormalTimer,
            ZigZagElliotEventTiming &fromTiming, ElliotAnalysisSchedule &fromSchedule) {
        if (!fromRedraw.resolveTimerTasks(fromEntryTick, fromBatching, fromTasks)) {
            return false;
        }

        fromNormalTimer = fromTasks.timerUpdateDue;
        if (fromTasks.timerUpdateDue) {
            fromTiming.captureNormalTimer(TimeLocal(), fromSchedule.getOverdueMilliseconds(fromEntryTick));
        }

        return true;
    }

    /**
     * 通常タイマーのチャート補助表示と、更新時刻を迎えた順位帯を描画する。
     *
     * @return 分析試行の診断へ渡す補助表示の所要時間（マイクロ秒）。
     */
    static ulong updateTimerAuxiliary(const ulong fromEntryTick, const bool fromTimerMode,
            ElliotChartController *fromChart, ZigZagElliotRankDeltaBandController &fromBand,
            ElliotChartRedrawSchedule &fromRedraw) {
        ulong auxiliaryStartMicroseconds = GetMicrosecondCount();
        fromChart.updateOnTimer(fromTimerMode);
        fromBand.onTimer(fromEntryTick, fromRedraw.isPending());

        return GetMicrosecondCount() - auxiliaryStartMicroseconds;
    }

    /**
     * 計測ラベルを更新し、分析を試行しなかった回だけ待機中の表示を反映する。
     * @return 待機中の表示更新を含まないラベルの処理時間（マイクロ秒）。
     */
    static ulong updateTimerStatus(const bool fromAnalysisAttempted, ElliotChartController *fromChart,
            UpdateTimingStats &fromStats, ElliotAnalysisSchedule &fromSchedule, ElliotAnalysisController *fromAnalysis,
            CurrencyStrengthPairRankController *fromStrength, ZigZagElliotSavedDisplays &fromSaved,
            DrawElliotPanel *fromPanel) {
        ulong labelStartMicroseconds = GetMicrosecondCount();
        fromChart.updateTimingStatus(
            fromStats, fromSchedule.getIntervalSeconds(), GetTickCount64());
        ulong labelMicroseconds = GetMicrosecondCount() - labelStartMicroseconds;

        if (!fromAnalysisAttempted && fromAnalysis != NULL
                && fromChart.updateIdle(fromAnalysis.getElliotAll())) {
            ZigZagElliotChartEventController::completeRedraw(fromChart, fromStrength, fromSaved, fromPanel);
        }

        return labelMicroseconds;
    }

    /**
     * 既存の処理時間表示を反映し、完了Timerの計測を保存する。
     * 診断表示は次のTimerへ反映し、自己計測のための二重描画は行わない。
     *
     * @param fromEntryTick Timer入口の単調増加ミリ秒
     * @param fromStartMicroseconds Timer入口の単調増加マイクロ秒
     * @param fromLabelMicroseconds 先に実行した更新診断ラベルの反映マイクロ秒
     * @param fromAnalysisExecuted 分析試行を含む場合true
     * @param fromBatch 計測ラベルの反映時間を今回のTimerに含めるための更新管理。
     * @param fromDrawBatch 計測ラベルより先に完了するチャート描画。
     * @param fromTiming イベント内の処理区間の計測。
     * @return 診断ログの出力時刻判定にも使う計測終了時刻（ミリ秒）。
     */
    static ulong completeTimerTiming(const ulong fromEntryTick, const ulong fromStartMicroseconds,
            const ulong fromLabelMicroseconds, const bool fromAnalysisExecuted, ZigZagElliotProcessingBatch &fromBatch,
            ZigZagElliotDrawBatch &fromDrawBatch, ZigZagElliotEventTiming &fromTiming,
            UpdateTimingStats &fromStats, ElliotChartController *fromChart) {
        fromTiming.markTimer(timerStatus);
        fromDrawBatch.finish(GetPointer(fromTiming));

        ulong labelStartMicroseconds = GetMicrosecondCount();
        fromBatch.finish();
        ulong endMicroseconds = GetMicrosecondCount();
        ulong endTick = GetTickCount64();
        ulong labelMicroseconds = fromLabelMicroseconds
            + endMicroseconds - labelStartMicroseconds;
        fromStats.recordTimer(fromEntryTick, endTick,
            endMicroseconds - fromStartMicroseconds, labelMicroseconds, fromAnalysisExecuted);
        if (fromStats.hasTimerGap()) {
            fromChart.recordSlowOperation(stageTimerGap,
                fromStats.getTimerGapMilliseconds() * 1000);
        }

        return endTick;
    }
};

#endif
