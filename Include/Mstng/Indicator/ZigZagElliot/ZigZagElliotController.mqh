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
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartDisplaySettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartEventController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisRequest.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDeferredWaveRedraw.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerBudgetScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerExecutor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerMeasurement.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerUpdateController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>
#include <Mstng\Log\LogUtil.mqh>

/**
 * ZigZagElliotインジケータのライフサイクルと実行順序を管理するクラス。
 */
class ZigZagElliotController : public ElliotTimerExecutor {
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
        this.versionLabel.initialize(this.timerMode, this.logger);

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
        if (fromId == CHARTEVENT_CLICK || fromId == CHARTEVENT_OBJECT_CLICK || fromId == CHARTEVENT_OBJECT_DRAG) {
            DrawChartActivity::noticeInteraction();
        }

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
                this.versionLabel.restoreIfDeleted(fromObjectName, this.logger);
                if (this.chartController != NULL) {
                    this.chartController.restoreInfoWidthButton(fromObjectName);
                }
                ZigZagElliotChartEventController::processObjectDelete(fromObjectName, this.savedDisplays,
                    this.elliotPanel, this.chartController, this.currencyStrengthController);
                break;
            case CHARTEVENT_OBJECT_DRAG:
            case CHARTEVENT_OBJECT_CHANGE:
                if (this.chartController != NULL) {
                    this.chartController.invalidateWaveObject(fromObjectName);
                }
                break;
            case CHARTEVENT_MOUSE_MOVE:
                this.rankDeltaBand.onMouseMove(fromMouseX, fromMouseY);
                break;
            case CHARTEVENT_CLICK:
                if (!this.consumeCloseClick(fromMouseX, fromMouseY)
                        && this.savedDisplays.handleBarClick(fromMouseX, fromMouseY, this.chartController)) {
                    this.recordSavedPanelInteraction();
                    this.syncComparisonWaves();
                }
                break;
            case CHARTEVENT_OBJECT_CLICK: {
                if (this.chartController != NULL && this.chartController.isInfoWidthButton(fromObjectName)) {
                    this.toggleInfoWidth();
                    this.suppressBarClick(fromMouseX, fromMouseY);
                    break;
                }

                bool wasVisible = this.elliotPanel != NULL && this.elliotPanel.isVisible();
                this.closeClickDeadline = 0;
                if (ZigZagElliotChartEventController::processObjectClick(fromObjectName, this.savedDisplays,
                        this.savedObjectCleanup, this.elliotPanel, this.chartController, this.analysisController,
                        this.currencyStrengthController)) {
                    if (this.elliotPanel != NULL && this.elliotPanel.isSavedAlertMode()) {
                        this.suppressBarClick(fromMouseX, fromMouseY);
                    }

                    this.syncPanelOptions();
                    this.recordSavedPanelInteraction();
                }

                if (this.elliotPanel != NULL && wasVisible != this.elliotPanel.isVisible()) {
                    if (wasVisible) {
                        this.suppressBarClick(fromMouseX, fromMouseY);
                    }
                    if (this.savedDisplays.hasAlerts()) {
                        this.savedDisplays.getAlerts().syncSelection();
                    }

                    if (this.savedDisplays.hasObservations()) {
                        this.savedDisplays.getObservations().syncSelectionLine();
                    }
                }

                this.syncComparisonWaves();
                break;
            }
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
        this.idleAnalysis.reset();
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
            if (this.expireChartCorrection(fromCurrentBarTime)) {
                this.completeRedraw();
            }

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
        if (!this.timerMode) {
            this.pollPanelOptions();
        }

        this.restoreLivePanelIfDue();
        if (!this.timerMode) {
            return;
        }

        ElliotTimerMeasurement measurement;
        measurement.start();

        ElliotTimerTasks tasks;
        if (!ZigZagElliotTimerUpdateController::prepareTimerTasks(measurement.entryTick, tasks,
                this.chartRedrawSchedule, this.timerManager.isBatchingEnabled(), this.normalTimerEvent,
                this.eventTiming, this.analysisSchedule)) {
            return;
        }

        DrawChartActivity::pollDisplay(measurement.entryTick);
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.eventTiming.beginTimer(tasks.chartChangeDue);
        ElliotTimerBudgetScope budgetScope(tasks.timerUpdateDue);
        if (tasks.timerUpdateDue) {
            this.executeTimerUpdate(measurement, drawBatch, tasks);
        } else {
            this.flushFallbackDraw(true, 0);
            this.updateTimerDisplays(tasks);
            drawBatch.finish(GetPointer(this.eventTiming));
        }
    }

    /**
     * 最外側のイベント終了時に呼び、早期return・保留描画・既存ログ出力まで計測する。
     * この診断ログの生成と出力だけは別区間として、次のTimer間隔へ対応付ける。
     */
    void completeEventTiming(const ZigZagElliotEventType fromType, const ulong fromStarted) {
        DrawChartActivity::finishDisplay();
        ElliotUpdateDiagnostics::completeEventTiming(fromType, fromStarted, this.timerMode,
            this.normalTimerEvent, this.eventTiming, this.logger, __FUNCTION__);
    }

    /**
     * タイマーと全Controllerを解放する。
     */
    void destroy() {
        this.panelIdleReturn.reset();
        this.closeClickDeadline = 0;
        this.liveJpyConversion.clear();
        this.deferFallback = false;
        this.pendingDrawBar = 0;
        DrawChartActivity::cancelRegular();
        this.timerManager.stop(this.chartRedrawSchedule);

        this.releaseControllers();
        this.cleanupOrphanedObjects();

        this.savedObjectCleanup.reset();
        this.resetRuntimeState(this.analysisSchedule.getIntervalSeconds());
        this.historyReadiness.reset();
    }

protected:
    /**
     * 通常タイマーと補完の期限確認、試行記録、分析、保留描画の確定を同じ順で行う。
     * @return 未実行、試行のみ、波動描画済みのいずれか。
     */
    virtual ElliotScheduledAnalysisResult executeScheduledAnalysis(ElliotAnalysisRequest &fromRequest) override {
        if (!fromRequest.beginIfDue(this.analysisSchedule, this.updateTimingStats, this.marketContext.timeFrame)) {
            return scheduledAnalysisSkipped;
        }

        ElliotDeferredWaveRedraw waveRedraw(this.analysisController, fromRequest.deferredWaves);
        if (this.chartController != NULL && fromRequest.needsRecovery(this.chartRedrawSchedule, this.updateTimingStats)) {
            waveRedraw.beginRecovery(this.chartController);
        }

        this.deferFallback = fromRequest.source == analysisCalculateFallback && fromRequest.gap >= (ulong)ZZE_CALCULATE_FALLBACK_MS;
        bool drawn = this.execute(fromRequest.source, fromRequest.analysisDataReady);
        this.deferFallback = false;
        if (ElliotTimerAnalysis::finish(waveRedraw, this.eventTiming, drawn)) {
            ZigZagElliotChartEventController::redrawRecoveredWaves(this.chartController, this.analysisController,
                this.currencyStrengthController, this.savedDisplays, this.elliotPanel, this.eventTiming);
        }

        return ElliotTimerAnalysis::attemptedResult(drawn);
    }

    /**
     * 保存観測の更新後に旧世代のアラートとパネルを回収する。
     * @param fromViewChanged 表示範囲変更時は通常更新の保留中でも最新範囲を反映する。
     */
    virtual void updateSavedDisplays(const bool fromViewChanged = false) override {
        this.updateM5ObservationDisplay(fromViewChanged);
        this.cleanupSavedDisplaysIfPending();
        this.eventTiming.markTimer(timerSavedDisplay);
    }

    /**
     * 最新範囲の保存表示を先に更新し、即時描画とタイマー描画を同じ経路へ渡す。
     */
    virtual bool processChartChange(const bool fromDeferWaves = false) override {
        this.updateSavedDisplays(true);

        return ZigZagElliotChartEventController::processChartChange(fromDeferWaves, this.rankDeltaBand,
            this.chartRedrawSchedule, this.savedDisplays, this.elliotPanel, this.chartController,
            this.analysisController, this.currencyStrengthController);
    }

private:
    /** 稼働中のプログラム版を示す固定ラベル。 */
    ZigZagElliotVersionLabel versionLabel;

    /** 再配置・閉じる操作のクリックのX座標。 */
    int closeClickX;

    /** 再配置・閉じる操作のクリックのY座標。 */
    int closeClickY;

    /** 同じ操作に続くチャートクリックを除外する期限。0は待機なし。 */
    ulong closeClickDeadline;

    /**
     * 保存データの選択や再取得を経由せず、現在の分析結果と順位を使って再配置する。
     */
    void toggleInfoWidth() {
        ElliotAll *live = NULL;
        if (this.analysisController != NULL) {
            live = this.analysisController.getElliotAll();
        }

        this.chartController.toggleInfoWidth(live);
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.redrawOnTop();
        }
        if (this.elliotPanel != NULL) {
            this.elliotPanel.requestBringToFront();
        }

        DrawChartRedrawBatch::request();
    }

    /**
     * ボタンと同じ操作に続くローソク足のクリック通知を除外する位置を記録する。
     */
    void suppressBarClick(const int fromX, const int fromY) {
        this.closeClickX = fromX;
        this.closeClickY = fromY;
        this.closeClickDeadline = GetTickCount64() + 300;
    }

    /**
     * 再配置・閉じる操作で当たり判定が変わるため、直後の同一座標の通知だけを一度除外する。
     */
    bool consumeCloseClick(const int fromX, const int fromY) {
        if (this.closeClickDeadline == 0) {
            return false;
        }

        ulong deadline = this.closeClickDeadline;
        this.closeClickDeadline = 0;

        return fromX == this.closeClickX && fromY == this.closeClickY && GetTickCount64() <= deadline;
    }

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
            this.flushFallbackDraw(false, fromCurrentBarTime);
            this.chartController.drawBidAsk();
        }
    }

    /**
     * テスターでは価格の進行に合わせて分析し、上下FITの状態変化を反映する。
     */
    void processTesterCalculate(const bool fromAnalysisDataReady) {
        this.execute(analysisTester, fromAnalysisDataReady);
        if (this.chartController.isInfoWidthPressed()) {
            this.toggleInfoWidth();
        }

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

        ulong started = GetMicrosecondCount();
        ElliotScheduledAnalysisResult result = this.executeScheduledAnalysis(request);
        DrawWorkload::recordStatus(fallbackCalculateUs, fallbackCalculateMaxUs, GetMicrosecondCount() - started);
        if (result == scheduledAnalysisSkipped) {
            return false;
        }

        this.analysisState.diagnostics.recordFallback(fromCurrentBarTime, request.gap, this.updateTimingStats.getLastState(),
            this.logger, request.advanceM1);

        return result == scheduledAnalysisDrawn;
    }

    /**
     * 通常チャートでは押下をポーリングせず、テスターでも操作対象の表示中だけ確認する。
     */
    void pollPanelOptions() {
        if (this.elliotPanel == NULL || !this.elliotPanel.isVisible()) {
            return;
        }

        if (this.elliotPanel.isAutoReturnTarget()) {
            this.pollPanelButton("AutoReturn");
        }

        if (ZigZagElliotConfig::supportsDatabaseAlertDisplay(this.marketContext.timeFrame)) {
            this.pollPanelButton("AlertFilter");
            if (this.elliotPanel.isSavedMode()) {
                this.pollPanelButton("SavedSource");
            }
        }
    }

    /**
     * ビジュアルテスターではパネルタイマーで押下を拾い、通常チャートと同じ操作を行う。
     */
    void pollPanelButton(const string fromKey) {
        string name = this.elliotPanel.getObjectPrefix() + fromKey;
        if (ObjectGetInteger(0, name, OBJPROP_STATE) != 0) {
            this.onChartEvent(CHARTEVENT_OBJECT_CLICK, name);
        }
    }

    /**
     * 自動復帰秒数を反映し、保存アラートの表示条件が変わった場合だけその場で再取得する。
     */
    void syncPanelOptions() {
        if (this.elliotPanel == NULL) {
            return;
        }

        int seconds = this.elliotPanel.getSavedAutoReturnSeconds();
        if (this.config.savedPanelAutoReturnSeconds != seconds) {
            this.config.savedPanelAutoReturnSeconds = seconds;
            ElliotChartDisplaySettings::savePanelOption("AutoReturn", seconds, this.logger);
        }

        bool enabled = this.elliotPanel.isAlertEnabled();
        bool entryOnly = this.elliotPanel.isAlertEntryOnly();
        if (!ZigZagElliotConfig::supportsDatabaseAlertDisplay(this.marketContext.timeFrame)
                || (this.savedDisplays.hasAlerts() == enabled
                    && (!enabled || this.config.databaseAlertDisplayEntryOnly == entryOnly))) {
            return;
        }

        this.config.databaseAlertDisplayEnabled = enabled;
        this.config.databaseAlertDisplayEntryOnly = entryOnly;
        if (!this.savedDisplays.changeAlertDisplay(this.marketContext, this.config, this.elliotPanel)) {
            this.config.databaseAlertDisplayEnabled = false;
            this.elliotPanel.enableAlertFilter(entryOnly, false, this.marketContext.timeFrame == PERIOD_M1);
            this.elliotPanel.draw();

            return;
        }

        int mode = 0;
        if (enabled) {
            mode = 2;
            if (entryOnly) {
                mode = 1;
            }

            this.savedDisplays.updateAlerts(iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0),
                this.chartController);
        }

        ElliotChartDisplaySettings::savePanelOption("AlertMode", mode, this.logger);
        this.savedDisplays.restoreAnalysisLayers(this.currencyStrengthController, this.elliotPanel);
        DrawChartRedrawBatch::request();
    }

    /**
     * パネルまたは保存アラートの印で処理済みのクリックを通知する。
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
        this.syncComparisonWaves();
    }

    /**
     * 元波動と補正波動の切替時だけチャートと前面レイヤーを更新する。
     */
    void syncComparisonWaves() {
        if (this.chartController == NULL || this.chartController.correctionBarTime() == 0
                || this.elliotPanel == NULL || this.analysisController == NULL) {
            return;
        }

        if (this.chartController.selectOriginalWaves(this.elliotPanel.isOriginalWaveSelected(),
                this.analysisController.getElliotAll())) {
            this.completeRedraw();
        }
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
     * M5保存情報の取得・整形・描画全体を、更新省略と失敗も含めて計測する。
     */
    void updateM5ObservationDisplay(bool fromViewChanged = false) {
        this.savedDisplays.refreshObservations(fromViewChanged, this.chartRedrawSchedule,
            this.chartController, this.logger, __FUNCTION__);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
