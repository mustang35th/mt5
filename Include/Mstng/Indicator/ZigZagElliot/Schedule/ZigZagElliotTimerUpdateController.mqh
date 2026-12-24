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
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>

/**
 * 1回のタイマー処理で入口から描画完了まで引き継ぐ計測情報。
 * 経過時間の計測と遅延判定で使用する時計を分けて保持する。
 */
struct ElliotTimerMeasurement {
    /** タイマー開始時刻（マイクロ秒）。 */
    ulong startMicroseconds;

    /** 遅延判定用の開始時刻（ミリ秒）。 */
    ulong entryTick;

    /** 今回の更新で分析を試みた場合true。 */
    bool analysisAttempted;

    /** 遅延復帰直後または高負荷時に、待機中の上下FIT確認と処理時間ラベルの反映を次回へ回す場合true。 */
    bool deferIdle;

    /** 描画完了前に診断ラベルの更新に要した時間（マイクロ秒）。 */
    ulong labelMicroseconds;

    /**
     * 入口で両方の時計を読み、今回の試行・延期状態を初期化する。
     */
    void start() {
        this.startMicroseconds = GetMicrosecondCount();
        this.entryTick = GetTickCount64();
        this.analysisAttempted = false;
        this.deferIdle = false;
        this.labelMicroseconds = 0;
    }

    /**
     * タイマー内で完了済みの処理だけを計測し、実行中の処理は中断しない。
     */
    bool isSlow() {
        return this.hasElapsed(ZZE_DISPLAY_BUDGET_MS);
    }

    /**
     * タイマー開始から指定したミリ秒以上経過したかを返す。
     */
    bool hasElapsed(const int fromBudgetMs) {
        ulong now = GetMicrosecondCount();

        return now >= this.startMicroseconds && now - this.startMicroseconds >= (ulong)fromBudgetMs * 1000;
    }
};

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
    static ulong updateTimerAuxiliary(const ulong fromEntryTick, const bool fromDeferAuxiliary, const bool fromTimerMode,
            ElliotChartController *fromChart, ZigZagElliotRankDeltaBandController &fromBand,
            ElliotChartRedrawSchedule &fromRedraw) {
        ulong auxiliaryStartMicroseconds = GetMicrosecondCount();
        fromChart.updateOnTimer(fromTimerMode, fromDeferAuxiliary);
        if (!fromDeferAuxiliary) {
            fromBand.onTimer(fromEntryTick, fromRedraw.isPending());
        }

        return GetMicrosecondCount() - auxiliaryStartMicroseconds;
    }

    /**
     * 計測ラベルを更新し、分析・遅延復帰のない回に待機中の表示を反映する。
     * @return 待機中の表示更新を含まないラベルの処理時間（マイクロ秒）。
     */
    static ulong updateTimerStatus(const bool fromSkipIdle, ElliotChartController *fromChart,
            UpdateTimingStats &fromStats, ElliotAnalysisSchedule &fromSchedule, ElliotAnalysisController *fromAnalysis,
            CurrencyStrengthPairRankController *fromStrength, ZigZagElliotSavedDisplays &fromSaved,
            DrawElliotPanel *fromPanel) {
        ulong labelStartMicroseconds = GetMicrosecondCount();
        fromChart.updateTimingStatus(
            fromStats, fromSchedule.getIntervalSeconds(), GetTickCount64());
        ulong labelMicroseconds = GetMicrosecondCount() - labelStartMicroseconds;

        if (!fromSkipIdle && fromAnalysis != NULL
                && fromChart.updateIdle(fromAnalysis.getElliotAll())) {
            ZigZagElliotChartEventController::completeRedraw(fromChart, fromStrength, fromSaved, fromPanel);
        }

        return labelMicroseconds;
    }

    /**
     * 既存の処理時間表示を反映し、完了Timerの計測を保存する。
     * 診断表示は次のTimerへ反映し、自己計測のための二重描画は行わない。
     *
     * @param fromMeasurement 今回の開始時刻・分析試行の有無・診断ラベルの更新時間。
     * @param fromBatch 計測ラベルの反映時間を今回のTimerに含めるための更新管理。
     * @param fromDrawBatch 計測ラベルより先に完了するチャート描画。
     * @param fromTiming イベント内の処理区間の計測。
     * @return 診断ログの出力時刻判定にも使う計測終了時刻（ミリ秒）。
     */
    static ulong completeTimerTiming(const ElliotTimerMeasurement &fromMeasurement,
            ZigZagElliotProcessingBatch &fromBatch,
            ZigZagElliotDrawBatch &fromDrawBatch, ZigZagElliotEventTiming &fromTiming,
            UpdateTimingStats &fromStats, ElliotChartController *fromChart) {
        fromTiming.markTimer(timerStatus);
        fromDrawBatch.finish(GetPointer(fromTiming));

        ulong labelStartMicroseconds = GetMicrosecondCount();
        fromBatch.finish(fromMeasurement.deferIdle);
        ulong endMicroseconds = GetMicrosecondCount();
        ulong endTick = GetTickCount64();
        ulong labelMicroseconds = fromMeasurement.labelMicroseconds
            + endMicroseconds - labelStartMicroseconds;
        fromStats.recordTimer(fromMeasurement.entryTick, endTick,
            endMicroseconds - fromMeasurement.startMicroseconds, labelMicroseconds, fromMeasurement.analysisAttempted);
        if (fromStats.hasTimerGap()) {
            fromChart.recordSlowOperation(stageTimerGap,
                fromStats.getTimerGapMilliseconds() * 1000);
        }

        return endTick;
    }
};

#endif
