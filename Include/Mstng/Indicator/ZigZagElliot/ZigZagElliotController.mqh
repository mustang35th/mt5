//+------------------------------------------------------------------+
//|                                       ZigZagElliotController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZagLineCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartEventController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartLifecycle.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisRequest.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDeferredWaveRedraw.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotMarkerRestoreBatch.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerDisplayPlan.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerUpdateController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>
#include <Mstng\Log\LogUtil.mqh>

/**
 * ZigZagElliotインジケータのライフサイクルと実行順序を管理するクラス。
 */
class ZigZagElliotController : public ZigZagElliotChartLifecycle {
public:
    /**
     * 実行状態と保持ポインタを初期化する。
     */
    ZigZagElliotController() {
        this.initializeDefaults();
    }

    /**
     * 保持リソースを解放する。
     */
    ~ZigZagElliotController() {
        this.destroy();
    }

    /**
     * 市場コンテキストと設定を使用して初期化する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromConfig ZigZagElliotTimeFramePolicyで時間足別の条件を確定した設定。
     * @return 初期化結果
     */
    int initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig
    ) {
        DrawChartRedrawBatch redrawBatch;
        this.destroy();

        this.marketContext = fromMarketContext;
        this.config = fromConfig;
        this.initializeRuntime();
        DrawChartViewCache::setSizeReuse(this.timerMode);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (!this.prepareInitialization(__FUNCTION__)) {
            return INIT_PARAMETERS_INCORRECT;
        }

        SymbolSelect(this.marketContext.symbolName, true);

        if (!this.initializeTimer()) {
            return INIT_FAILED;
        }

        this.historyReadiness.requestHistory();
        if (!this.initializeControllers(__FUNCTION__)) {
            return INIT_FAILED;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.connectElliotPanel();
        this.showWaitingPanel();

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return INIT_SUCCEEDED;
    }

    /**
     * チャートイベントを処理する。
     *
     * @param fromId イベントID
     * @param fromObjectName オブジェクト名
     * @param fromMouseX マウス移動時のチャート内の横位置。
     * @param fromMouseY マウス移動時のチャート内の縦位置。
     */
    void onChartEvent(
        const int fromId,
        const string fromObjectName,
        const int fromMouseX = 0,
        const int fromMouseY = 0
    ) {
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        switch (fromId) {
            case CHARTEVENT_CHART_CHANGE:
                DrawChartViewCache::invalidate();
                if (ZigZagElliotChartEventController::requestChartChange(this.chartRedrawSchedule,
                        this.timerManager.isBatchingEnabled())) {
                    this.processChartChange();
                }
                break;
            case CHARTEVENT_OBJECT_DELETE:
                // 削除イベントを受け取れるチャートでは定期巡回を待たず照合する。
                if (StringFind(fromObjectName, DrawWaveObjectCache::getPrefix()) == 0) {
                    DrawObjectCheckSchedule::noticeDeletion(fromObjectName, true);
                } else if (StringFind(fromObjectName, DrawZigZagLineCache::getPrefix()) == 0) {
                    DrawObjectCheckSchedule::noticeDeletion(fromObjectName, false);
                }
                break;
            case CHARTEVENT_OBJECT_DRAG:
            case CHARTEVENT_OBJECT_CHANGE:
                if (this.chartController != NULL) {
                    this.chartController.invalidateWaveObject(fromObjectName);
                }
                break;
            case CHARTEVENT_MOUSE_MOVE:
                ZigZagElliotChartEventController::processMouseMove(this.rankDeltaBand, this.savedDisplays,
                    fromMouseX, fromMouseY);
                break;
            case CHARTEVENT_OBJECT_CLICK:
                if (ZigZagElliotChartEventController::processObjectClick(fromObjectName, this.savedDisplays,
                        this.savedObjectCleanup, this.elliotPanel, this.chartController, this.analysisController,
                        this.currencyStrengthController)) {
                    this.recordSavedPanelInteraction();
                }
                break;
            default:
                this.cleanupSavedDisplaysIfPending();
                break;
        }
    }

    /**
     * チャート足の時刻から帯を更新し、波動分析の待機中も順位の変化を反映する。
     */
    void updateRankDeltaBand(const int fromRatesTotal, const int fromPrevCalculated, const datetime &fromTime[]) {
        this.rankDeltaBand.update(fromRatesTotal, fromPrevCalculated, fromTime, this.chartRedrawSchedule.isPending());
    }

    /**
     * LIVEの通常Timer待機中に届いたチャート入力だけを診断へ渡す。
     */
    void recordLiveCalculation(const int fromTotal, const int fromPrevious, const datetime fromBar,
            const datetime &fromTimes[], const long &fromVolumes[]) {
        if (!this.timerMode) {
            return;
        }

        ElliotLiveCalculation calculation;
        calculation.ratesTotal = fromTotal;
        calculation.prevCalculated = fromPrevious;
        calculation.barTime = fromBar;
        calculation.timeFrame = this.marketContext.timeFrame;

        ElliotUpdateDiagnostics::recordLiveCalculation(calculation, fromTimes, fromVolumes,
            this.analysisState.bars, this.eventTiming, this.analysisState.diagnostics, this.logger);
    }

    /**
     * OnCalculateイベントを処理する。
     *
     * @param fromRatesTotal 全バー数
     * @param fromPrevCalculated OnCalculateの前回計算済みバー数
     * @param fromCurrentBarTime OnCalculateの最新足時刻。0の場合は各表示側で取得する
     * @return 次回計算用の処理済みバー数
     */
    int onCalculate(const int fromRatesTotal, const int fromPrevCalculated = 0,
            const datetime fromCurrentBarTime = 0) {
        DrawChartViewCache::observeSeries(fromCurrentBarTime, fromRatesTotal, fromPrevCalculated);
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        if (!this.prepareCalculate()) {
            return fromRatesTotal;
        }

        ulong calculateStartMicroseconds = this.chartController.startSlowOperation();
        ZigZagElliotProcessingBatch processingBatch(this.chartController);

        bool isAnalysisDataReady = false;
        if (!this.checkWarmup(isAnalysisDataReady)) {
            // 表示バッファが未計算の間は処理済みとして返さない。
            processingBatch.finish(this.timerMode);

            return 0;
        }

        this.chartController.updateOnCalculate(
            this.timerMode, fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);

        if (this.timerMode) {
            this.processLiveCalculate(fromCurrentBarTime, isAnalysisDataReady);
            processingBatch.finish(true);
            this.chartController.completeSlowOperation(stageCalculate, calculateStartMicroseconds);
        } else {
            this.processTesterCalculate(isAnalysisDataReady);
        }

        return fromRatesTotal;
    }

    /**
     * OnTimerイベントを処理する。
     */
    void onTimer() {
        this.normalTimerEvent = false;
        this.restoreLivePanelIfDue();
        if (!this.timerMode) {
            return;
        }

        ElliotTimerMeasurement measurement;
        measurement.startMicroseconds = GetMicrosecondCount();
        measurement.entryTick = GetTickCount64();

        ElliotTimerTasks tasks;
        if (!ZigZagElliotTimerUpdateController::prepareTimerTasks(measurement.entryTick, tasks,
                this.chartRedrawSchedule, this.timerManager.isBatchingEnabled(), this.normalTimerEvent,
                this.eventTiming, this.analysisSchedule)) {
            return;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.eventTiming.beginTimer(tasks.chartChangeDue);
        if (tasks.timerUpdateDue) {
            DrawSyncTiming::setTimerBudgetActive(true);
            this.executeTimerUpdate(measurement, drawBatch, tasks);
            DrawSyncTiming::setTimerBudgetActive(false);
        } else {
            this.updateTimerDisplays(tasks);
            drawBatch.finish(GetPointer(this.eventTiming));
        }
    }

    /**
     * 最外側のイベント終了時に呼び、早期return・保留描画・既存ログ出力まで計測する。
     * この診断ログの生成と出力だけは別区間として、次のTimer間隔へ対応付ける。
     */
    void completeEventTiming(const ZigZagElliotEventType fromType, const ulong fromStarted) {
        ElliotUpdateDiagnostics::completeEventTiming(fromType, fromStarted, this.timerMode,
            this.normalTimerEvent, this.eventTiming, this.logger, __FUNCTION__);
    }

    /**
     * タイマーと全Controllerを解放する。
     */
    void destroy() {
        this.panelIdleReturn.reset();
        this.liveJpyConversion.clear();
        this.timerManager.stop(this.chartRedrawSchedule);

        this.releaseControllers();
        this.cleanupOrphanedObjects();

        this.savedObjectCleanup.reset();
        this.resetRuntimeState(this.analysisSchedule.getIntervalSeconds());
        this.historyReadiness.reset();
    }

private:
    /**
     * 保存表示を実行モードに応じて更新し、チャート処理を開始できるか確認する。
     */
    bool prepareCalculate() {
        // 通常チャートはタイマーで保存観測を更新する。テスターは価格の進行に合わせる。
        if (this.timerMode) {
            this.cleanupSavedDisplaysIfPending();
        } else {
            this.updateSavedDisplays();
        }

        return this.chartController != NULL;
    }

    /**
     * 初回の履歴準備が完了するまでチャート更新を保留する。
     * @param fromAnalysisDataReady 今回の準備確認を分析側で再利用できる場合true。
     */
    bool checkWarmup(bool &fromAnalysisDataReady) {
        fromAnalysisDataReady = false;
        if (!this.historyReadiness.isWarmingUp()) {
            return true;
        }

        fromAnalysisDataReady = this.isAnalysisDataReady();
        if (!fromAnalysisDataReady) {
            this.logTesterProgress("価格履歴待ち");

            return false;
        }

        return true;
    }

    /**
     * 通常チャートでは遅延時だけ分析を補い、補完描画がなければ気配値を更新する。
     */
    void processLiveCalculate(const datetime fromCurrentBarTime, const bool fromAnalysisDataReady) {
        if (!this.tryCalculateFallback(fromCurrentBarTime, fromAnalysisDataReady)) {
            this.chartController.drawBidAsk();
        }
    }

    /**
     * テスターでは価格の進行に合わせて分析し、上下FITの状態変化を反映する。
     */
    void processTesterCalculate(const bool fromAnalysisDataReady) {
        this.execute(analysisTester, fromAnalysisDataReady);

        if (this.analysisController != NULL
                && this.chartController.syncVerticalFitButtonState(
                    this.analysisController.getElliotAll()
                )) {
            this.completeRedraw();
        }
    }

    /**
     * タイマー途絶時の補完と、初回検出時に判定期限が迫ったM1足の前倒しを行う。
     * 期限と再試行予約は通常分析と共有し、タイマー自体の更新・計測は進めない。
     * @return 波動とともにBid・Askを描画した場合true。
     */
    bool tryCalculateFallback(const datetime fromCurrentBarTime, const bool fromAnalysisDataReady) {
        ElliotAnalysisRequest request;
        if (!request.prepareFallback(fromCurrentBarTime, fromAnalysisDataReady, this.marketContext.timeFrame,
                this.analysisState.bars, this.analysisSchedule, this.updateTimingStats)) {
            return false;
        }

        ElliotScheduledAnalysisResult result = this.executeScheduledAnalysis(request);
        if (result == scheduledAnalysisSkipped) {
            return false;
        }

        this.analysisState.diagnostics.recordFallback(fromCurrentBarTime, request.gap, this.updateTimingStats.getLastState(),
            this.logger, request.advanceM1);

        return result == scheduledAnalysisDrawn;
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

    /**
     * 分析予定に達した未処理足を保存表示より先に判定する。再試行の間隔は変えない。
     * 画面変更と重なる場合は失敗時に直前の波動を復帰し、同じ波動を二度描かない。
     */
    bool prioritizeBar(ElliotTimerMeasurement &fromMeasurement, const bool fromChartChange) {
        ElliotAnalysisRequest request;
        if (!request.preparePriority(fromMeasurement.entryTick, fromChartChange, this.marketContext,
                this.analysisSchedule, this.analysisState.bars, this.analysisController)) {
            return false;
        }

        ElliotMarkerRestoreBatch markers(GetPointer(this.savedDisplays), true);
        ElliotScheduledAnalysisResult result = this.executeScheduledAnalysis(request);
        markers.finish();
        fromMeasurement.analysisAttempted = result != scheduledAnalysisSkipped;
        this.eventTiming.markTimer(timerUpdate);

        return result == scheduledAnalysisDrawn || (request.deferredWaves && fromMeasurement.analysisAttempted);
    }

    /**
     * 通常更新を実行し、描画を反映してからタイマーの計測を完了する。
     */
    void executeTimerUpdate(ElliotTimerMeasurement &fromMeasurement,
            ZigZagElliotDrawBatch &fromDrawBatch, const ElliotTimerTasks &fromTasks) {
        if (this.chartController == NULL) {
            return;
        }

        ZigZagElliotProcessingBatch processingBatch(this.chartController);
        fromMeasurement.analysisAttempted = false;
        bool wavesHandled = this.prioritizeBar(fromMeasurement, fromTasks.chartChangeDue);
        ElliotTimerDisplayPlan plan;
        plan.prepare(fromMeasurement, fromTasks.chartChangeDue, this.updateTimingStats,
            this.chartRedrawSchedule, this.savedDisplays);

        this.updateTimerContent(fromMeasurement, fromTasks, plan, wavesHandled);

        // 分析・アラート・保存処理後に、残った待機時描画だけを調整する。
        bool skipIdleStatus = plan.resolveIdle(fromMeasurement, this.chartRedrawSchedule);
        fromMeasurement.labelMicroseconds = ZigZagElliotTimerUpdateController::updateTimerStatus(
            skipIdleStatus, this.chartController,
            this.updateTimingStats, this.analysisSchedule,
            this.analysisController, this.currencyStrengthController, this.savedDisplays, this.elliotPanel);

        ulong endTick = ZigZagElliotTimerUpdateController::completeTimerTiming(fromMeasurement,
            processingBatch, fromDrawBatch, this.eventTiming, this.updateTimingStats, this.chartController);
        this.timingDiagnostics.recordTimerWindow(this.updateTimingStats.getTimerMilliseconds(),
            plan.deferSaved, plan.deferAuxiliary);
        this.flushTimerDiagnostics(endTick);
        this.eventTiming.markTimer(timerDiagnostics);
    }

    /**
     * 保存表示を先に更新するか、分析とアラート処理の後に一度だけ更新するかを切り替える。
     * 保留の解除と復元要求の消費は分け、処理時間超過時の次回復元を妨げない。
     */
    void updateTimerContent(ElliotTimerMeasurement &fromMeasurement, const ElliotTimerTasks &fromTasks,
            ElliotTimerDisplayPlan &fromPlan, const bool fromWavesHandled) {
        ElliotMarkerRestoreBatch markers(GetPointer(this.savedDisplays), fromPlan.combineSaved);
        if (fromPlan.shouldDrawSavedFirst()) {
            fromPlan.deferredWaves = this.updateTimerDisplays(fromTasks, fromWavesHandled);
        }

        this.updateTimerAnalysisAndAlerts(fromMeasurement, fromPlan);
        markers.finish();
        if (fromPlan.shouldDrawCombined(fromMeasurement, this.chartRedrawSchedule)) {
            this.updateSavedDisplays();
        }
    }

    /**
     * 補助表示の実測時間を分析に渡す。優先分析済みの回は再分析せず、
     * 分析を試行しなかった回だけ保存アラートを読み込む。
     */
    void updateTimerAnalysisAndAlerts(ElliotTimerMeasurement &fromMeasurement, ElliotTimerDisplayPlan &fromPlan) {
        fromPlan.resolveAuxiliary(fromMeasurement, this.chartRedrawSchedule);
        ulong auxiliaryMicroseconds = ZigZagElliotTimerUpdateController::updateTimerAuxiliary(
            fromMeasurement.entryTick, fromPlan.deferAuxiliary, this.timerMode, this.chartController,
            this.rankDeltaBand, this.chartRedrawSchedule);
        this.eventTiming.markTimer(timerAuxiliary);

        if (!fromMeasurement.analysisAttempted) {
            fromMeasurement.analysisAttempted = this.executeTimerAnalysisIfDue(fromMeasurement.entryTick,
                auxiliaryMicroseconds, fromPlan.deferredWaves);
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
     * 補助表示の更新後に分析時刻を確認し、試行開始を記録してから分析する。
     *
     * @return 分析結果の成否にかかわらず、今回のタイマーで分析を試行した場合はtrue。
     */
    bool executeTimerAnalysisIfDue(const ulong fromEntryTick, const ulong fromAuxiliaryMicroseconds,
            const bool fromDeferredWaves) {
        ElliotAnalysisRequest request;
        request.prepareTimer(fromEntryTick, fromAuxiliaryMicroseconds, fromDeferredWaves);

        return this.executeScheduledAnalysis(request) != scheduledAnalysisSkipped;
    }

    /**
     * 通常タイマーと補完の期限確認、試行記録、分析、保留描画の確定を同じ順で行う。
     * @return 未実行、試行のみ、波動描画済みのいずれか。
     */
    ElliotScheduledAnalysisResult executeScheduledAnalysis(ElliotAnalysisRequest &fromRequest) {
        if (!fromRequest.beginIfDue(this.analysisSchedule, this.updateTimingStats, this.marketContext.timeFrame)) {
            return scheduledAnalysisSkipped;
        }

        ElliotDeferredWaveRedraw waveRedraw(this.analysisController, fromRequest.deferredWaves);
        if (this.chartController != NULL && fromRequest.needsRecovery(this.chartRedrawSchedule, this.updateTimingStats)) {
            waveRedraw.beginRecovery(this.chartController);
        }

        bool drawn = this.execute(fromRequest.source, fromRequest.analysisDataReady);
        if (ElliotTimerAnalysis::finish(waveRedraw, this.eventTiming, drawn)) {
            ZigZagElliotChartEventController::redrawRecoveredWaves(this.chartController, this.analysisController,
                this.currencyStrengthController, this.savedDisplays, this.elliotPanel, this.eventTiming);
        }

        return ElliotTimerAnalysis::attemptedResult(drawn);
    }

    /**
     * 今回の計測を確定してから、定期ログと遅延ログを順に出力する。
     */
    void flushTimerDiagnostics(const ulong fromEndTick) {
        ElliotUpdateDiagnostics::flushTimerDiagnostics(fromEndTick, this.timerMode, this.timingDiagnostics,
            this.updateTimingStats, this.chartController, this.logger);
    }

    /**
     * パネルまたは保存マーカーで処理済みのクリックを通知する。
     */
    void recordSavedPanelInteraction() {
        this.panelIdleReturn.recordInteraction(this.elliotPanel);
    }

    /**
     * タイマーから保存パネルの自動復帰を確認する。
     */
    void restoreLivePanelIfDue() {
        this.savedDisplays.restoreLiveIfDue(this.panelIdleReturn, this.elliotPanel,
            this.config.savedPanelAutoReturnSeconds, this.chartController);
    }

    /**
     * 固定パネルを最前面へ戻してチャートを再描画する。
     */
    void completeRedraw() {
        ZigZagElliotChartEventController::completeRedraw(this.chartController, this.currencyStrengthController,
            this.savedDisplays, this.elliotPanel);
    }

    /**
     * DB表示の設定・履歴準備によらず、単独稼働を確認して旧世代のアラートとパネルを回収する。
     */
    void cleanupSavedDisplaysIfPending() {
        this.savedDisplays.cleanupIfPending(this.savedObjectCleanup, this.elliotPanel);
    }

    /**
     * 初期化失敗や異常終了で残った所有オブジェクトを最終削除する。
     */
    void cleanupOrphanedObjects() {
        ZigZagElliotObjectCleanup::clear();
    }

    /**
     * 全実行経路で従来のログ出力元を維持し、分析の実行順序は共通処理に委ねる。
     */
    bool execute(const ElliotAnalysisSource fromSource, const bool fromAnalysisDataReady) {
        return this.executeAnalysis(fromSource, fromAnalysisDataReady, __FUNCTION__);
    }

    /**
     * 保存観測の更新後に旧世代のアラートとパネルを回収する。
     * @param fromViewChanged 表示範囲変更時は通常更新の保留中でも最新範囲を反映する。
     */
    void updateSavedDisplays(const bool fromViewChanged = false) {
        this.updateM5ObservationDisplay(fromViewChanged);
        this.cleanupSavedDisplaysIfPending();
        this.eventTiming.markTimer(timerSavedDisplay);
    }

    /**
     * M5保存情報の取得・整形・描画全体を、更新省略と失敗も含めて計測する。
     */
    void updateM5ObservationDisplay(bool fromViewChanged = false) {
        this.savedDisplays.refreshObservations(fromViewChanged, this.chartRedrawSchedule,
            this.chartController, this.logger, __FUNCTION__);
    }

    /**
     * 最新範囲の保存表示を先に更新し、即時描画とタイマー描画を同じ経路へ渡す。
     */
    bool processChartChange(const bool fromDeferWaves = false) {
        this.updateSavedDisplays(true);

        return ZigZagElliotChartEventController::processChartChange(fromDeferWaves, this.rankDeltaBand,
            this.chartRedrawSchedule, this.savedDisplays, this.elliotPanel, this.chartController,
            this.analysisController, this.currencyStrengthController);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
