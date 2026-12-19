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
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisExecutor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotChartEventController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotPanelAutoReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDeferredWaveRedraw.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerManager.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerUpdateController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfigValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotControllerFactory.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * ZigZagElliotインジケータのライフサイクルと実行順序を管理するクラス。
 */
class ZigZagElliotController : public ElliotAnalysisExecutor {
public:
    /**
     * 実行状態と保持ポインタを初期化する。
     */
    ZigZagElliotController() {
        this.currencyStrengthController = NULL;
        this.elliotPanel = NULL;
        this.savedObjectCleanup.reset();
        this.analysisController = NULL;
        this.chartController = NULL;
        this.alertController = NULL;
        this.timerMode = true;
        this.analysisSchedule.reset(ZZE_DEFAULT_ANALYSIS_SECONDS);
        this.resetRuntimeState();
        this.historyReadiness.reset();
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
                if (ZigZagElliotChartEventController::requestChartChange(this.chartRedrawSchedule,
                        this.timerManager.isBatchingEnabled())) {
                    this.processChartChange();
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
        if (this.timerMode) {
            if (this.marketContext.timeFrame == PERIOD_M1) {
                this.barDiagnostics.observeM1(fromBar);
            }

            datetime processed = this.barProcessingState.getLastProcessedTime();
            this.eventTiming.recordCalculation(fromTotal, fromPrevious, fromBar, fromTimes, fromVolumes, processed);
            this.barDiagnostics.observe(processed, fromBar, this.eventTiming.getPendingBars(),
                fromTimes, fromPrevious, this.logger);
        }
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
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        if (!this.prepareCalculate()) {
            return fromRatesTotal;
        }

        ulong calculateStartMicroseconds = this.chartController.startSlowOperation();
        ZigZagElliotProcessingBatch processingBatch(this.chartController);

        bool isAnalysisDataReady = false;
        if (!this.checkWarmup(isAnalysisDataReady)) {
            // 表示バッファが未計算の間は処理済みとして返さない。
            return 0;
        }

        this.chartController.updateOnCalculate(
            this.timerMode, fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);

        if (this.timerMode) {
            this.processLiveCalculate(fromCurrentBarTime, isAnalysisDataReady);
            processingBatch.finish();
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

        ulong timerStartMicroseconds = GetMicrosecondCount();
        ulong timerEntryTick = GetTickCount64();
        ElliotTimerTasks tasks;
        if (!this.prepareTimerTasks(timerEntryTick, tasks)) {
            return;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.eventTiming.beginTimer(tasks.chartChangeDue);
        bool deferredWaves = this.updateTimerDisplays(tasks);
        if (tasks.timerUpdateDue) {
            this.executeTimerUpdate(timerEntryTick, timerStartMicroseconds, drawBatch, deferredWaves);
        } else {
            drawBatch.finish(GetPointer(this.eventTiming));
        }
    }

    /**
     * 最外側のイベント終了時に呼び、早期return・保留描画・既存ログ出力まで計測する。
     * この診断ログの生成と出力だけは別区間として、次のTimer間隔へ対応付ける。
     */
    void completeEventTiming(const ZigZagElliotEventType fromType, const ulong fromStarted) {
        if (!this.timerMode) {
            return;
        }

        ulong ended = GetMicrosecondCount();
        bool normalTimer = fromType == elliotTimerEvent && this.normalTimerEvent;
        this.eventTiming.record(fromType, fromStarted, ended, normalTimer);
        string detail = this.eventTiming.takeLog(ended);
        if (detail != "") {
            this.logger.info(__FUNCTION__, detail);
            this.eventTiming.recordDiagnostic(ended, GetMicrosecondCount());
        }
    }

    /**
     * タイマーと全Controllerを解放する。
     */
    void destroy() {
        this.panelIdleReturn.reset();
        this.liveJpyConversion.clear();
        this.timerManager.stop(this.chartRedrawSchedule);

        this.rankDeltaBand.destroy();
        this.savedDisplays.release();
        ZigZagElliotControllerFactory::releaseAlertAndChart(this.alertController, this.chartController, this.elliotPanel);
        ZigZagElliotControllerFactory::releaseStrengthAndAnalysis(this.currencyStrengthController, this.analysisController);

        this.cleanupOrphanedObjects();

        this.savedObjectCleanup.reset();
        this.analysisSchedule.reset(this.analysisSchedule.getIntervalSeconds());
        this.resetRuntimeState();
        this.historyReadiness.reset();
    }

private:
    /** 保存表示の最後の操作から現在表示へ戻るまでの待機状態。 */
    ZigZagElliotPanelAutoReturn panelIdleReturn;

    /** 順位差増減帯の履歴と描画制御。 */
    ZigZagElliotRankDeltaBandController rankDeltaBand;

    /** 実行環境に応じたタイマーの登録と解除。 */
    ZigZagElliotTimerManager timerManager;

    /** 画面変更と既存1秒更新を独立して管理する。 */
    ElliotChartRedrawSchedule chartRedrawSchedule;

    /** 今回のTimerが通常1秒周期の処理へ進んだ場合true。 */
    bool normalTimerEvent;

    /** 旧世代のDBアラートとパネルの回収状態。 */
    ZigZagElliotObjectCleanup savedObjectCleanup;

    /**
     * 設定を受け取った後に実行モード、テスター進捗、分析間隔とログを初期化する。
     */
    void initializeRuntime() {
        this.timerMode = !Util::isStrategyTester();
        this.testerProgress.reset(!this.timerMode, GetTickCount64(),
            this.config.mtf3In3AlertTesterSaveStartTime, this.config.mtf3In3AlertDatabaseEnabled);
        this.analysisSchedule.reset(ZZE_DEFAULT_ANALYSIS_SECONDS);
        this.resetRuntimeState();
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
    }

    /**
     * 設定、分析時間足、保存表示の順に確認し、パラメーター不正となる失敗をまとめる。
     */
    bool prepareInitialization(const string fromMethod) {
        if (!this.validateInitializationSettings(fromMethod)) {
            return false;
        }

        if (!this.historyReadiness.initialize(this.marketContext, this.timerMode)) {
            this.logger.error(
                fromMethod,
                "failed to build analysis timeframe range"
            );

            return false;
        }

        return this.savedDisplays.initialize(this.marketContext, this.config, this.logger);
    }

    /**
     * 履歴や表示の初期化前に設定を確認し、呼び出し元のメソッド名で記録する。
     */
    bool validateInitializationSettings(const string fromMethod) {
        string error = ZigZagElliotConfigValidator::validateSettings(
            this.config, !this.timerMode, (bool)MQLInfoInteger(MQL_OPTIMIZATION));
        if (error != "") {
            this.logger.error(fromMethod, error);

            return false;
        }

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(
                fromMethod,
                StringFormat(
                    "timerMode = %s",
                    (string)this.timerMode
                )
            );
        }

        return true;
    }

    /**
     * 生成・初期化・終了時に共通する診断と判定の実行状態を初期化する。
     * 分析間隔と履歴準備は呼び出し元ごとに設定する。
     */
    void resetRuntimeState() {
        this.updateTimingStats.reset();
        this.timingDiagnostics.reset();
        this.eventTiming.reset();
        this.normalTimerEvent = false;
        this.barProcessingState.reset();
        this.barDiagnostics.reset();
        this.gapRequirements.reset();
        this.currencyStrengthWaitState.reset();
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
        if (fromCurrentBarTime <= this.barProcessingState.getLastProcessedTime()) {
            return false;
        }

        ulong now = GetTickCount64();
        ulong gap = this.updateTimingStats.getElapsedSinceTimer(now);
        bool advanceM1 = false;
        if (this.marketContext.timeFrame == PERIOD_M1 && this.analysisSchedule.observeM1Bar(fromCurrentBarTime)) {
            advanceM1 = ElliotBarDecision::wouldMissM1Deadline(
                fromCurrentBarTime, this.analysisSchedule.getRemainingMilliseconds(now));
        }

        if (!advanceM1 && gap < (ulong)ZZE_CALCULATE_FALLBACK_MS) {
            return false;
        }

        ElliotScheduledAnalysisResult result = this.executeScheduledAnalysis(
            analysisCalculateFallback, now, 0, false, fromAnalysisDataReady, advanceM1);
        if (result == scheduledAnalysisSkipped) {
            return false;
        }

        this.barDiagnostics.recordFallback(fromCurrentBarTime, gap, this.updateTimingStats.getLastState(),
            this.logger, advanceM1);

        return result == scheduledAnalysisDrawn;
    }

    /**
     * 今回の更新対象を確定し、通常更新がある場合だけ復旧前の状態を記録する。
     */
    bool prepareTimerTasks(const ulong fromEntryTick, ElliotTimerTasks &fromTasks) {
        if (!this.chartRedrawSchedule.resolveTimerTasks(fromEntryTick, this.timerManager.isBatchingEnabled(), fromTasks)) {
            return false;
        }

        this.normalTimerEvent = fromTasks.timerUpdateDue;
        if (fromTasks.timerUpdateDue) {
            this.eventTiming.captureNormalTimer(TimeLocal(), this.analysisSchedule.getOverdueMilliseconds(fromEntryTick));
        }

        return true;
    }

    /**
     * 画面変更時は最新範囲で保存表示も更新するため、通常の保存表示更新と重ねない。
     * @return 波動の再描画を通常分析まで保留した場合true。
     */
    bool updateTimerDisplays(const ElliotTimerTasks &fromTasks) {
        if (fromTasks.chartChangeDue) {
            bool canDefer = ElliotDeferredWaveRedraw::canDefer(fromTasks.timerUpdateDue, this.analysisController,
                this.analysisSchedule, this.marketContext.timeFrame);
            bool deferredWaves = this.processChartChange(canDefer);
            this.eventTiming.markTimer(timerChartChange);

            return deferredWaves;
        }

        if (fromTasks.timerUpdateDue) {
            this.updateSavedDisplays();
        }

        return false;
    }

    /**
     * 通常更新を実行し、描画を反映してからタイマーの計測を完了する。
     */
    void executeTimerUpdate(const ulong fromEntryTick, const ulong fromStarted,
            ZigZagElliotDrawBatch &fromDrawBatch, const bool fromDeferredWaves) {
        if (this.chartController == NULL) {
            return;
        }

        ZigZagElliotProcessingBatch processingBatch(this.chartController);
        ulong auxiliaryMicroseconds = ZigZagElliotTimerUpdateController::updateTimerAuxiliary(fromEntryTick,
            this.timerMode, this.chartController, this.rankDeltaBand, this.chartRedrawSchedule);
        this.eventTiming.markTimer(timerAuxiliary);

        bool analysisAttempted = this.executeTimerAnalysisIfDue(fromEntryTick, auxiliaryMicroseconds, fromDeferredWaves);
        this.eventTiming.markTimer(timerUpdate);

        ulong labelMicroseconds = ZigZagElliotTimerUpdateController::updateTimerStatus(analysisAttempted,
            this.chartController, this.updateTimingStats, this.analysisSchedule, this.analysisController,
            this.currencyStrengthController, this.savedDisplays, this.elliotPanel);
        this.eventTiming.markTimer(timerStatus);
        fromDrawBatch.finish(GetPointer(this.eventTiming));

        ulong endTick = ZigZagElliotTimerUpdateController::completeTimerTiming(fromEntryTick, fromStarted,
            labelMicroseconds, analysisAttempted, processingBatch, this.updateTimingStats, this.chartController);
        this.flushTimerDiagnostics(endTick);
        this.eventTiming.markTimer(timerDiagnostics);
    }

    /**
     * 補助表示の更新後に分析時刻を確認し、試行開始を記録してから分析する。
     *
     * @return 分析結果の成否にかかわらず、今回のタイマーで分析を試行した場合はtrue。
     */
    bool executeTimerAnalysisIfDue(const ulong fromEntryTick, const ulong fromAuxiliaryMicroseconds,
            const bool fromDeferredWaves) {
        return this.executeScheduledAnalysis(analysisTimer, fromEntryTick, fromAuxiliaryMicroseconds,
            fromDeferredWaves, false) != scheduledAnalysisSkipped;
    }

    /**
     * 通常タイマーと補完の期限確認、試行記録、分析、保留描画の確定を同じ順で行う。
     * @return 未実行、試行のみ、波動描画済みのいずれか。
     */
    ElliotScheduledAnalysisResult executeScheduledAnalysis(const ElliotAnalysisSource fromSource,
            const ulong fromEntryTick, const ulong fromAuxiliaryMicroseconds,
            const bool fromDeferredWaves, const bool fromAnalysisDataReady, const bool fromAdvanceM1 = false) {
        if (!ElliotTimerAnalysis::beginIfDue(this.analysisSchedule, this.updateTimingStats,
                this.marketContext.timeFrame, fromEntryTick, fromAuxiliaryMicroseconds,
                fromDeferredWaves || fromAdvanceM1)) {
            return scheduledAnalysisSkipped;
        }

        ElliotDeferredWaveRedraw waveRedraw(this.analysisController, fromDeferredWaves);
        bool drawn = this.execute(fromSource, fromAnalysisDataReady);
        if (ElliotTimerAnalysis::finish(waveRedraw, this.eventTiming, drawn)) {
            this.eventTiming.markTimer(timerUpdate);
            this.chartController.redrawDeferredWaves(this.analysisController.getElliotAll());
            this.completeRedraw();
            this.eventTiming.markTimer(timerChartChange);
        }

        if (drawn) {
            return scheduledAnalysisDrawn;
        }

        return scheduledAnalysisAttempted;
    }

    /**
     * 今回の計測を確定してから、定期ログと遅延ログを順に出力する。
     */
    void flushTimerDiagnostics(const ulong fromEndTick) {
        ElliotUpdateDiagnostics::flushTimerDiagnostics(fromEndTick, this.timerMode, this.timingDiagnostics,
            this.updateTimingStats, this.chartController, this.logger);
    }

    /**
     * 通常時の描画・分析タイマーとビジュアルテスターの自動復帰タイマーを設定する。
     */
    bool initializeTimer() {
        string error = this.timerManager.start(this.timerMode, this.config.savedPanelAutoReturnSeconds,
            this.analysisSchedule, this.chartRedrawSchedule);
        if (error != "") {
            this.logger.error(__FUNCTION__, error);

            return false;
        }

        return true;
    }

    /**
     * 履歴要求後に各コントローラーを生成し、成功した場合だけ波動パネルを用意する。
     */
    bool initializeControllers(const string fromMethod) {
        if (!this.createControllers()) {
            this.logger.error(
                fromMethod,
                "ZigZagElliot controller initialization failed"
            );

            return false;
        }

        return ZigZagElliotControllerFactory::createElliotPanel(this.elliotPanel);
    }

    /**
     * 現在表示と有効な保存表示に同じ波動パネルを接続する。
     */
    void connectElliotPanel() {
        this.chartController.setElliotPanel(this.elliotPanel);
        this.elliotPanel.setSavedAutoReturnSeconds(this.config.savedPanelAutoReturnSeconds);
        this.savedDisplays.connectPanel(this.elliotPanel);
    }

    /**
     * 最初の分析が完了するまで銘柄と待機状態を表示する。
     */
    void showWaitingPanel() {
        ElliotPanelData waitingPanel;
        waitingPanel.symbolName = this.marketContext.symbolName;
        waitingPanel.digits = this.marketContext.digits;
        waitingPanel.status = "分析データの準備待ち";
        this.elliotPanel.updateLive(waitingPanel);
    }

    /**
     * 各責務のControllerを作成する。
     *
     * @return すべて初期化できた場合true
     */
    bool createControllers() {
        return ZigZagElliotControllerFactory::createAnalysisController(this.marketContext, this.config,
                this.timerMode, this.analysisController)
            && ZigZagElliotControllerFactory::createAlertController(this.marketContext, this.config,
                this.testerProgress, this.alertController)
            && ZigZagElliotControllerFactory::createChartController(this.marketContext, this.config,
                this.analysisController, this.chartController)
            && ZigZagElliotControllerFactory::createStrengthController(this.marketContext, this.config,
                this.gapRequirements, this.currencyStrengthController)
            && this.rankDeltaBand.initialize(this.marketContext.symbolName, this.config, this.timerMode)
            && this.analysisController.initializeOutput();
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
        if (!this.savedDisplays.hasObservations()
                || (!fromViewChanged && this.chartRedrawSchedule.isPending())) {
            return;
        }

        ulong startMicroseconds = this.startSlowOperation();
        string timing = this.savedDisplays.updateObservations(fromViewChanged);
        this.completeSlowOperation(stageM5ObservationUpdate, startMicroseconds);
        if (timing != "") {
            ulong logStartMicroseconds = this.startSlowOperation();
            this.logger.info(__FUNCTION__, timing);
            this.completeSlowOperation(stageLogOutput, logStartMicroseconds);
        }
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
