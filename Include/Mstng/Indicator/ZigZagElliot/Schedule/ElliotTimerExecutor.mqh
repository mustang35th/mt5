//+------------------------------------------------------------------+
//|                                          ElliotTimerExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIMER_EXECUTOR_MQH
#define MSTNG_ELLIOT_TIMER_EXECUTOR_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartLifecycle.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisRequest.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDeferredWaveRedraw.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotStatusRestoreBatch.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerDisplayPlan.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerMeasurement.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerUpdateController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDiagnostics.mqh>

/**
 * 通常タイマーで優先足の分析、保存表示、補助描画、計測を順に実行する。
 * チャート変更と計算イベントでも使用する処理は派生クラスに委ねる。
 */
class ElliotTimerExecutor : public ZigZagElliotChartLifecycle {
protected:
    /**
     * 予定した分析を計算イベントと同じ経路で実行する。
     */
    virtual ElliotScheduledAnalysisResult executeScheduledAnalysis(ElliotAnalysisRequest &fromRequest) = 0;

    /**
     * 最新の表示範囲で保存データを更新する。
     */
    virtual void updateSavedDisplays(const bool fromViewChanged = false) = 0;

    /**
     * 表示範囲の変更を反映し、波動の再描画を保留した場合はtrueを返す。
     */
    virtual bool processChartChange(const bool fromDeferWaves = false) = 0;

    /**
     * 通常更新を実行し、描画を反映してからタイマーの計測を完了する。
     */
    void executeTimerUpdate(ElliotTimerMeasurement &fromMeasurement,
            ZigZagElliotDrawBatch &fromDrawBatch, const ElliotTimerTasks &fromTasks) {
        if (this.chartController == NULL) {
            return;
        }

        ZigZagElliotProcessingBatch processingBatch(this.chartController);
        ElliotTimerDisplayPlan plan;
        this.prioritizeBar(fromMeasurement, fromTasks.chartChangeDue, plan);
        plan.prepare(fromMeasurement, fromTasks.chartChangeDue, this.updateTimingStats,
            this.chartRedrawSchedule, this.savedDisplays, this.analysisSchedule.isDue(fromMeasurement.entryTick));

        this.updateTimerContent(fromMeasurement, fromTasks, plan);
        // 新しい分析で描画済みの場合は補完予約が解除されている。
        this.flushFallbackDraw(true, 0);

        // 新規足の判定を優先し、保存待ちは通常更新の最後に最大1件だけ再試行する。
        if (this.alertController != NULL) {
            this.alertController.retryPendingSnapshotIfDue();
        }

        this.restorePendingWaves();
        this.finishTimerUpdate(fromMeasurement, plan, processingBatch, fromDrawBatch);
    }

    /**
     * 画面変更時は最新範囲で保存表示も更新するため、通常の保存表示更新と重ねない。
     * @return 波動の再描画を通常分析まで保留した場合true。
     */
    bool updateTimerDisplays(const ElliotTimerTasks &fromTasks, const bool fromWavesHandled = false) {
        if (fromTasks.chartChangeDue) {
            bool canDefer = fromWavesHandled || ElliotDeferredWaveRedraw::canDefer(fromTasks.timerUpdateDue, this.analysisController,
                this.analysisSchedule, this.marketContext.timeFrame);
            bool deferredWaves = this.processChartChange(canDefer);
            this.eventTiming.markTimer(timerChartChange);

            return !fromWavesHandled && deferredWaves;
        }

        if (fromTasks.timerUpdateDue) {
            this.updateSavedDisplays();
        }

        return false;
    }

private:
    /**
     * 判定と保存の後、通常経路で描画されなかった波動だけを最新の成功結果から復元する。
     */
    void restorePendingWaves() {
        bool regular = DrawChartActivity::takeRegular();
        if ((!regular && !DrawChartActivity::needsWaves()) || this.analysisController == NULL) {
            return;
        }

        ElliotAll *latest = this.analysisController.getElliotAll();
        if (latest == NULL || !latest.isAnalysisSucceeded) {
            return;
        }

        ulong started = 0;
        if (regular) {
            this.eventTiming.markTimer(timerUpdate);
            started = GetMicrosecondCount();
        }

        this.chartController.drawAll(latest);
        if (regular) {
            DrawWorkload::recordStatus(regularDrawUs, regularDrawMaxUs, GetMicrosecondCount() - started);
            this.eventTiming.markTimer(timerWaveDraw);
        }

        ZigZagElliotChartEventController::completeRedraw(this.chartController, this.currencyStrengthController,
            this.savedDisplays, this.elliotPanel);
    }

    /**
     * 分析予定に達した未処理足を保存表示より先に判定する。再試行の間隔は変えない。
     * 画面変更と重なる場合は失敗時に直前の波動を復帰し、同じ波動を二度描かない。
     */
    void prioritizeBar(ElliotTimerMeasurement &fromMeasurement, const bool fromChartChange,
            ElliotTimerDisplayPlan &fromPlan) {
        ElliotAnalysisRequest request;
        if (!request.preparePriority(fromMeasurement.entryTick, fromChartChange, this.marketContext,
                this.analysisSchedule, this.analysisState.bars, this.analysisController)) {
            fromPlan.resolvePriority(fromMeasurement, scheduledAnalysisSkipped, false);

            return;
        }

        ElliotStatusRestoreBatch statusBatch(GetPointer(this.savedDisplays), true);
        ElliotScheduledAnalysisResult result = this.executeScheduledAnalysis(request);
        statusBatch.finish();
        fromPlan.resolvePriority(fromMeasurement, result, request.deferredWaves);
        this.eventTiming.markTimer(timerUpdate);
    }

    /**
     * 保存表示を先に更新するか、分析とアラート処理の後に一度だけ更新するかを切り替える。
     * 保留の解除と復元要求の消費は分け、処理時間超過時の次回復元を妨げない。
     */
    void updateTimerContent(ElliotTimerMeasurement &fromMeasurement, const ElliotTimerTasks &fromTasks,
            ElliotTimerDisplayPlan &fromPlan) {
        ElliotStatusRestoreBatch statusBatch(GetPointer(this.savedDisplays), fromPlan.combineSaved);
        if (fromPlan.shouldDrawSavedFirst()) {
            fromPlan.deferredWaves = this.updateTimerDisplays(fromTasks, fromPlan.wavesHandled);
        }

        this.updateTimerAnalysisAndAlerts(fromMeasurement, fromPlan);
        statusBatch.finish();
        if (fromPlan.shouldDrawCombined(fromMeasurement, this.chartRedrawSchedule)) {
            this.updateSavedDisplays();
        }
    }

    /**
     * 補助表示の直前に延期を決め、分析の診断に必要な実測時間を返す。
     */
    ulong updateTimerAuxiliaryDisplays(ElliotTimerMeasurement &fromMeasurement, ElliotTimerDisplayPlan &fromPlan) {
        fromPlan.resolveAuxiliary(fromMeasurement, this.chartRedrawSchedule);
        ulong auxiliaryMicroseconds = ZigZagElliotTimerUpdateController::updateTimerAuxiliary(
            fromMeasurement.entryTick, fromPlan.deferAuxiliary, this.timerMode, this.chartController,
            this.rankDeltaBand, this.chartRedrawSchedule);
        this.eventTiming.markTimer(timerAuxiliary);

        return auxiliaryMicroseconds;
    }

    /**
     * 補助表示の実測時間を分析に渡す。優先分析済みの回は再分析せず、
     * 分析を試行しなかった回だけ保存アラートを読み込む。
     */
    void updateTimerAnalysisAndAlerts(ElliotTimerMeasurement &fromMeasurement, ElliotTimerDisplayPlan &fromPlan) {
        ulong auxiliaryMicroseconds = this.updateTimerAuxiliaryDisplays(fromMeasurement, fromPlan);
        ElliotAnalysisRequest request;
        if (fromPlan.prepareRegularAnalysis(fromMeasurement, auxiliaryMicroseconds, request)) {
            fromPlan.recordAnalysisResult(fromMeasurement, this.executeScheduledAnalysis(request));
            this.eventTiming.markTimer(timerUpdate);
        }

        // 分析と保存アラートのDB読込を同じタイマーに重ねない。
        if (!fromMeasurement.analysisAttempted && this.savedDisplays.flushAlerts(fromMeasurement.entryTick,
                fromPlan.isAlertBusy(fromMeasurement, this.chartRedrawSchedule),
                this.chartController, this.currencyStrengthController, this.elliotPanel)) {
            this.eventTiming.markTimer(timerSavedDisplay);
        }
    }

    /**
     * 待機時の表示を調整し、描画を確定した後で今回の診断を記録する。
     */
    void finishTimerUpdate(ElliotTimerMeasurement &fromMeasurement, ElliotTimerDisplayPlan &fromPlan,
            ZigZagElliotProcessingBatch &fromBatch, ZigZagElliotDrawBatch &fromDrawBatch) {
        bool skipIdleStatus = fromPlan.resolveIdle(fromMeasurement, this.chartRedrawSchedule);
        // 大幅な同期待ちでは処理時間ラベルも一度だけ延期し、計測終了と描画確定は必ず行う。
        fromMeasurement.labelMicroseconds = 0;
        if (!fromMeasurement.deferIdle || !DrawSyncTiming::waitReached(100000)) {
            fromMeasurement.labelMicroseconds = ZigZagElliotTimerUpdateController::updateTimerStatus(
                skipIdleStatus, this.chartController,
                this.updateTimingStats, this.analysisSchedule,
                this.analysisController, this.currencyStrengthController, this.savedDisplays, this.elliotPanel);
        }

        ulong endTick = ZigZagElliotTimerUpdateController::completeTimerTiming(fromMeasurement,
            fromBatch, fromDrawBatch, this.eventTiming, this.updateTimingStats, this.chartController);
        this.timingDiagnostics.recordTimerWindow(this.updateTimingStats.getTimerMilliseconds(),
            fromPlan.deferSaved, fromPlan.deferAuxiliary);
        this.flushTimerDiagnostics(endTick);
        this.eventTiming.markTimer(timerDiagnostics);
    }

    /**
     * 今回の計測を確定してから、定期ログと遅延ログを順に出力する。
     */
    void flushTimerDiagnostics(const ulong fromEndTick) {
        ElliotUpdateDiagnostics::flushTimerDiagnostics(fromEndTick, this.timerMode, this.timingDiagnostics,
            this.updateTimingStats, this.chartController, this.logger);
    }
};

#endif // MSTNG_ELLIOT_TIMER_EXECUTOR_MQH
