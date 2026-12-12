//+------------------------------------------------------------------+
//|                                       ZigZagElliotController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawCurrencyStrengthRankDeltaRibbon.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthWaitState.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotHistoryReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotPanelIdleReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotEventTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotLivePanelBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotPanelInteraction.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotRankDeltaBandHistory.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTimingDiagnostics.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 一つのイベントで発生したパネル更新とチャート再描画を、終了時に順番に反映する。
 */
class ZigZagElliotDrawBatch {
public:
    /**
     * パネルの描画要求を保留する。チャート再描画はメンバーのスコープで保留する。
     *
     * @param fromPanel 共有パネル。未初期化の場合はNULL。
     */
    ZigZagElliotDrawBatch(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
        if (this.panel != NULL) {
            this.panel.beginDrawBatch();
        }
    }

    /**
     * 早期returnでもパネルを先に描画し、最後にチャートへ一度だけ反映する。
     */
    ~ZigZagElliotDrawBatch() {
        this.finish();
    }

    /**
     * 計測終了前に保留中の描画を反映する。複数回呼ばれても再描画しない。
     */
    void finish() {
        if (this.panel != NULL) {
            this.panel.endDrawBatch();
            this.panel = NULL;
        }

        this.redrawBatch.finish();
    }

private:
    /** イベント中だけ参照する共有パネル。 */
    DrawElliotPanel *panel;

    /** パネルの反映が済むまでチャート再描画を保留する。 */
    DrawChartRedrawBatch redrawBatch;
};

/**
 * ZigZagElliotインジケータのライフサイクルと実行順序を管理するクラス。
 */
class ZigZagElliotController {
public:
    /**
     * 実行状態と保持ポインタを初期化する。
     */
    ZigZagElliotController() {
        this.currencyStrengthController = NULL;
        this.rankDeltaBandHistory = NULL;
        this.rankDeltaRibbon = NULL;
        this.lastRankDeltaBandCheck = 0;
        this.databaseAlertDisplayController = NULL;
        this.m5ObservationDisplayController = NULL;
        this.elliotPanel = NULL;
        this.databaseAlertCleanupPending = true;
        this.analysisController = NULL;
        this.chartController = NULL;
        this.alertController = NULL;
        this.timerMode = true;
        this.chartChangeBatchingEnabled = false;
        this.analysisSchedule.reset(30);
        this.updateTimingStats.reset();
        this.timingDiagnostics.reset();
        this.eventTiming.reset();
        this.normalTimerEvent = false;
        this.lastProcessedBarTime = 0;
        this.currencyStrengthWaitState.reset();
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
     * @param fromConfig インジケータ設定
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
        if (this.marketContext.timeFrame == PERIOD_H1) {
            this.config.applyH1EntryPolicy();
        }
        this.timerMode = !Util::isStrategyTester();
        this.testerProgress.reset(!this.timerMode, GetTickCount64(),
            this.config.mtf3In3AlertTesterSaveStartTime, this.config.mtf3In3AlertDatabaseEnabled);
        this.analysisSchedule.reset(30);
        this.updateTimingStats.reset();
        this.timingDiagnostics.reset();
        this.eventTiming.reset();
        this.normalTimerEvent = false;
        this.lastProcessedBarTime = 0;
        this.currencyStrengthWaitState.reset();
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (this.config.savedPanelAutoReturnSeconds < 0) {
            this.logger.error(__FUNCTION__, "保存表示の自動復帰秒数は0以上で指定してください。");

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(
                __FUNCTION__,
                StringFormat(
                    "timerMode = %s",
                    (string)this.timerMode
                )
            );
        }

        if (!isH1W1ConfirmationModeValid(
                this.config.h1W1ConfirmationMode
        )) {
            this.logger.error(
                __FUNCTION__,
                "H1 W1 confirmation mode is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!isH1DirectionAlignmentModeValid(
                this.config.h1DirectionAlignmentMode
        )) {
            this.logger.error(
                __FUNCTION__,
                "H1 direction alignment mode is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!isH1Ema200ConfirmationModeValid(
                this.config.h1Ema200ConfirmationMode
        )) {
            this.logger.error(
                __FUNCTION__,
                "H1 EMA200 confirmation mode is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!isElliotParentDisplayRangeValid(this.config.elliotParentDisplayRange)) {
            this.logger.error(__FUNCTION__, "Elliott parent display range is invalid.");

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!isElliotHigherTimeFrameDisplayCountValid(
                this.config.elliotHigherTimeFrameDisplayCount
        )) {
            this.logger.error(
                __FUNCTION__,
                "Elliott higher timeframe display count is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.config.currencyStrengthEnabled
                && !CurrencyStrengthCalculationProfile
                    ::isVoteWeightModeValid(
                        this.config.currencyStrengthVoteWeightMode
                    )) {
            this.logger.error(
                __FUNCTION__,
                "currency strength vote weight mode is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.config.mtf3In3AlertDatabaseEnabled
                && this.config.mtf3In3AlertDatabaseFileName == "") {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot database file name is empty."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (Util::isStrategyTester()
                && this.config.mtf3In3AlertDatabaseEnabled
                && this.config.mtf3In3AlertTesterSaveStartTime < 0) {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot tester database save start time is invalid."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.timerMode
                && this.config.mtf3In3AlertDatabaseEnabled
                && !MQLInfoInteger(MQL_OPTIMIZATION)
                && !this.config.mtf3In3AlertDatabaseUseCommonFolder) {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot database requires Common folder in Strategy Tester."
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.historyReadiness.initialize(this.marketContext, this.timerMode)) {
            this.logger.error(
                __FUNCTION__,
                "failed to build analysis timeframe range"
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.config.databaseAlertDisplayEnabled
                && (this.marketContext.timeFrame == PERIOD_M1 || this.marketContext.timeFrame == PERIOD_M5 || this.marketContext.timeFrame == PERIOD_M15
                    || this.marketContext.timeFrame == PERIOD_H1)) {
            this.databaseAlertDisplayController = new DatabaseAlertDisplayController();
            if (this.databaseAlertDisplayController == NULL
                    || !this.databaseAlertDisplayController.initialize(this.marketContext, this.config)) {
                return INIT_PARAMETERS_INCORRECT;
            }
        }

        if (this.config.m5ObservationDisplayEnabled
                && (this.marketContext.timeFrame == PERIOD_M1 || this.marketContext.timeFrame == PERIOD_M5
                    || this.marketContext.timeFrame == PERIOD_H1)) {
            this.m5ObservationDisplayController = new M5ObservationDisplayController();
            if (this.m5ObservationDisplayController == NULL
                    || !this.m5ObservationDisplayController.initialize(this.marketContext, this.config)) {
                this.logger.error(__FUNCTION__, "M5 observation display settings are invalid");
                return INIT_PARAMETERS_INCORRECT;
            }
        }

        SymbolSelect(this.marketContext.symbolName, true);

        if (this.timerMode) {
            this.analysisSchedule.reset(1);
            this.analysisSchedule.setLiveSlot(TerminalInfoString(TERMINAL_DATA_PATH), ChartID());
            this.chartRedrawSchedule.reset(GetTickCount64());
            this.chartChangeBatchingEnabled = EventSetMillisecondTimer(100);
            if (!this.chartChangeBatchingEnabled && !EventSetTimer(this.analysisSchedule.getIntervalSeconds())) {
                this.logger.error(__FUNCTION__, "ZigZagElliot timer initialization failed");

                return INIT_FAILED;
            }
        }

        if (!this.timerMode && MQLInfoInteger(MQL_VISUAL_MODE)
                && this.config.savedPanelAutoReturnSeconds > 0 && !EventSetTimer(1)) {
            this.logger.error(__FUNCTION__, "ZigZagElliot panel timer initialization failed");

            return INIT_FAILED;
        }

        this.historyReadiness.requestHistory();

        if (!this.createControllers()) {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot controller initialization failed"
            );

            return INIT_FAILED;
        }

        this.elliotPanel = new DrawElliotPanel(0,
            "ZzePanel-" + IntegerToString((long)GetMicrosecondCount()) + "-");
        if (this.elliotPanel == NULL) {
            return INIT_FAILED;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.chartController.setElliotPanel(this.elliotPanel);
        this.elliotPanel.setSavedAutoReturnSeconds(this.config.savedPanelAutoReturnSeconds);
        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.setPanel(this.elliotPanel);
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.setPanel(this.elliotPanel);
        }

        ElliotPanelData waitingPanel;
        waitingPanel.symbolName = this.marketContext.symbolName;
        waitingPanel.digits = this.marketContext.digits;
        waitingPanel.status = "分析データの準備待ち";
        this.elliotPanel.updateLive(waitingPanel);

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
        if (fromId == CHARTEVENT_CHART_CHANGE) {
            if (this.chartChangeBatchingEnabled) {
                this.chartRedrawSchedule.request(GetTickCount64());
            } else {
                this.processChartChange();
            }

            return;
        }

        if (fromId == CHARTEVENT_OBJECT_DRAG || fromId == CHARTEVENT_OBJECT_CHANGE) {
            if (this.chartController != NULL) {
                this.chartController.invalidateWaveObject(fromObjectName);
            }

            return;
        }

        if (fromId == CHARTEVENT_MOUSE_MOVE) {
            if (this.rankDeltaRibbon != NULL) {
                this.rankDeltaRibbon.handleMouseMove(fromMouseX, fromMouseY, this.rankDeltaBandHistory);
            }

            if (this.m5ObservationDisplayController != NULL) {
                this.m5ObservationDisplayController.onMouseMove(fromMouseX, fromMouseY);
            }

            return;
        }

        if (fromId == CHARTEVENT_OBJECT_CLICK
                && ZigZagElliotPanelInteraction::onObjectClick(fromObjectName, this.elliotPanel,
                    this.databaseAlertDisplayController, this.m5ObservationDisplayController,
                    this.chartController)) {
            this.recordSavedPanelInteraction();
            return;
        }

        this.prepareDatabaseAlertDisplay();
        if (this.chartController == NULL
                || this.analysisController == NULL) {
            return;
        }

        ElliotAll *elliotAll =
            this.analysisController.getElliotAll();
        bool isRedrawn = false;

        if (fromId != CHARTEVENT_OBJECT_CLICK) {
            return;
        }

        ulong startMicroseconds = this.chartController.startSlowOperation();
        isRedrawn = this.chartController.onObjectClick(
            fromObjectName,
            elliotAll
        );

        if (isRedrawn) {
            this.completeRedraw();
        }

        this.chartController.completeSlowOperation(stageChartEvent, startMicroseconds);
    }

    /**
     * チャート足の時刻から帯を更新し、波動分析の待機中も順位の変化を反映する。
     */
    void updateRankDeltaBand(const int fromRatesTotal, const int fromPrevCalculated, const datetime &fromTime[]) {
        if (this.rankDeltaBandHistory == NULL || this.rankDeltaRibbon == NULL) {
            return;
        }

        int revision = this.rankDeltaBandHistory.getRevision();
        if (!this.rankDeltaBandHistory.update(fromRatesTotal, fromPrevCalculated, fromTime, TimeCurrent())) {
            return;
        }

        if (revision != this.rankDeltaBandHistory.getRevision()
                || AuxiliaryUpdateSchedule::isDue(GetTickCount64(), this.lastRankDeltaBandCheck,
                    10000, ChartID(), 2, Util::isStrategyTester())) {
            this.drawRankDeltaBand();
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
        if (this.m5ObservationDisplayController != NULL) {
            this.updateM5ObservationDisplay();
        }

        this.prepareDatabaseAlertDisplay();
        if (this.chartController == NULL) {
            return fromRatesTotal;
        }

        ulong calculateStartMicroseconds = this.chartController.startSlowOperation();
        this.chartController.beginProcessingTimeUpdateBatch();

        bool isAnalysisDataReady = false;

        if (this.historyReadiness.isWarmingUp()) {
            isAnalysisDataReady = this.isAnalysisDataReady();

            if (!isAnalysisDataReady) {
                this.logTesterProgress("価格履歴待ち");
                this.chartController.endProcessingTimeUpdateBatch();

                // 表示バッファが未計算の間は処理済みとして返さない。
                return 0;
            }
        }

        this.chartController.updateOnCalculate(
            this.timerMode, fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);

        if (this.timerMode) {
            this.chartController.drawBidAsk();
            this.chartController.endProcessingTimeUpdateBatch();
            this.chartController.completeSlowOperation(stageCalculate, calculateStartMicroseconds);

            return fromRatesTotal;
        }

        this.execute(isAnalysisDataReady);

        if (this.analysisController != NULL
                && this.chartController.syncVerticalFitButtonState(
                    this.analysisController.getElliotAll()
                )) {
            this.completeRedraw();
        }

        this.chartController.endProcessingTimeUpdateBatch();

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
        bool timerUpdateDue = true;
        bool chartChangeDue = false;
        if (this.chartChangeBatchingEnabled) {
            timerUpdateDue = this.chartRedrawSchedule.takeTimerUpdate(timerEntryTick);
            chartChangeDue = this.chartRedrawSchedule.takeChartChange(timerEntryTick);
            if (!timerUpdateDue && !chartChangeDue) {
                return;
            }
        }

        this.normalTimerEvent = timerUpdateDue;
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        if (chartChangeDue) {
            this.processChartChange();
        }
        if (!timerUpdateDue) {
            return;
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.updateM5ObservationDisplay();
        }

        this.prepareDatabaseAlertDisplay();
        if (this.chartController == NULL) {
            return;
        }

        this.chartController.beginProcessingTimeUpdateBatch();
        ulong auxiliaryStartMicroseconds = GetMicrosecondCount();
        this.chartController.updateOnTimer(this.timerMode);
        if (this.rankDeltaRibbon != NULL
                && AuxiliaryUpdateSchedule::isDue(timerEntryTick, this.lastRankDeltaBandCheck,
                    10000, ChartID(), 2, Util::isStrategyTester())) {
            this.drawRankDeltaBand();
        }

        ulong auxiliaryMicroseconds = GetMicrosecondCount() - auxiliaryStartMicroseconds;

        this.analysisSchedule.prepare(this.marketContext.timeFrame);

        if (!this.isExecuteTimerElapsed()) {
            ulong labelStartMicroseconds = GetMicrosecondCount();
            this.chartController.updateTimingStatus(
                this.updateTimingStats, this.analysisSchedule.getIntervalSeconds(), GetTickCount64());
            ulong labelMicroseconds = GetMicrosecondCount() - labelStartMicroseconds;

            if (this.analysisController != NULL
                    && this.chartController.updateIdle(
                        this.analysisController.getElliotAll()
                    )) {
                this.completeRedraw();
            }

            drawBatch.finish();
            this.completeTimerTiming(
                timerEntryTick, timerStartMicroseconds, labelMicroseconds, false);

            return;
        }

        this.analysisSchedule.recordAttempt(GetTickCount64());
        this.updateTimingStats.beginAttempt(
            timerEntryTick, this.analysisSchedule.getLastAttemptTick(), this.analysisSchedule.getIntervalSeconds(), auxiliaryMicroseconds);
        this.execute();
        ulong labelStartMicroseconds = GetMicrosecondCount();
        this.chartController.updateTimingStatus(
            this.updateTimingStats, this.analysisSchedule.getIntervalSeconds(), GetTickCount64());
        ulong labelMicroseconds = GetMicrosecondCount() - labelStartMicroseconds;
        drawBatch.finish();
        this.completeTimerTiming(
            timerEntryTick, timerStartMicroseconds, labelMicroseconds, true);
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
        EventKillTimer();
        this.chartChangeBatchingEnabled = false;
        this.chartRedrawSchedule.reset(0);

        this.rankDeltaBandMouseMove.release();
        if (this.rankDeltaRibbon != NULL) {
            delete this.rankDeltaRibbon;
            this.rankDeltaRibbon = NULL;
        }

        if (this.rankDeltaBandHistory != NULL) {
            delete this.rankDeltaBandHistory;
            this.rankDeltaBandHistory = NULL;
        }

        this.lastRankDeltaBandCheck = 0;

        if (this.m5ObservationDisplayController != NULL) {
            delete this.m5ObservationDisplayController;
            this.m5ObservationDisplayController = NULL;
        }

        if (this.databaseAlertDisplayController != NULL) {
            delete this.databaseAlertDisplayController;
            this.databaseAlertDisplayController = NULL;
        }

        if (this.alertController != NULL) {
            delete this.alertController;
            this.alertController = NULL;
        }

        if (this.chartController != NULL) {
            delete this.chartController;
            this.chartController = NULL;
        }

        if (this.elliotPanel != NULL) {
            delete this.elliotPanel;
            this.elliotPanel = NULL;
        }

        if (this.currencyStrengthController != NULL) {
            delete this.currencyStrengthController;
            this.currencyStrengthController = NULL;
        }

        if (this.analysisController != NULL) {
            delete this.analysisController;
            this.analysisController = NULL;
        }

        this.cleanupOrphanedObjects();

        this.databaseAlertCleanupPending = true;
        this.analysisSchedule.reset(this.analysisSchedule.getIntervalSeconds());
        this.updateTimingStats.reset();
        this.timingDiagnostics.reset();
        this.eventTiming.reset();
        this.normalTimerEvent = false;
        this.lastProcessedBarTime = 0;
        this.currencyStrengthWaitState.reset();
        this.historyReadiness.reset();
    }

private:
    /** 保存表示の最後の操作から現在表示へ戻るまでの待機状態。 */
    ElliotPanelIdleReturn panelIdleReturn;

    /** テスター専用の進捗出力と保存成功件数。 */
    ZigZagElliotTesterProgress testerProgress;

    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** インジケータ設定。 */
    ZigZagElliotConfig config;

    /** ロガー。 */
    Logger logger;

    /** 通貨強弱制御。 */
    CurrencyStrengthPairRankController *currencyStrengthController;

    /** 長中期・中短期をまとめたチャート足ごとの順位差履歴。 */
    ZigZagElliotRankDeltaBandHistory *rankDeltaBandHistory;

    /** メインチャートの2段の順位差増減帯。 */
    DrawCurrencyStrengthRankDeltaRibbon *rankDeltaRibbon;

    /** 同一チャート内で共有するツールチップ用のマウス移動通知。 */
    ChartMouseMoveSubscription rankDeltaBandMouseMove;

    /** 最後に帯の表示位置とマウス通知を確認した時刻（ミリ秒）。 */
    ulong lastRankDeltaBandCheck;

    /** Elliott分析制御。 */
    ElliotAnalysisController *analysisController;

    /** 分析履歴の同期・必要本数・再要求状態。 */
    ElliotHistoryReadiness historyReadiness;

    /** チャート表示制御。 */
    ElliotChartController *chartController;

    /** MTF_3in3アラート制御。 */
    Mtf3In3AlertController *alertController;

    /** タイマー実行の場合true。 */
    bool timerMode;

    /** 通常チャートで100msタイマーによる画面変更の集約が可能な場合true。 */
    bool chartChangeBatchingEnabled;

    /** 画面変更と既存1秒更新を独立して管理する。 */
    ElliotChartRedrawSchedule chartRedrawSchedule;

    /** 分析の初回・間隔・前回試行時刻。 */
    ElliotAnalysisSchedule analysisSchedule;

    /** 現在の分析更新時に取得したJPY換算。再描画・行選択では更新しない。 */
    JpyPipConversion liveJpyConversion;

    /** 通常チャートの分析試行間隔・成功間隔・遅延を保持する診断値。 */
    UpdateTimingStats updateTimingStats;

    /** イベント全体と通常Timer間の空白を対応付ける診断。 */
    ZigZagElliotEventTiming eventTiming;

    /** 今回のTimerが通常1秒周期の処理へ進んだ場合true。 */
    bool normalTimerEvent;

    /** 更新診断ログの文面と出力間隔を管理する。 */
    ZigZagElliotTimingDiagnostics timingDiagnostics;

    /** テスター分析およびアラート処理済みの最新バー時刻。 */
    datetime lastProcessedBarTime;

    /** 通貨強弱の固定対象M5と、準備完了・待機中・期限切れの管理。 */
    CurrencyStrengthWaitState currencyStrengthWaitState;

    /** 通常版M1・M5・M15・H1の保存済みアラート表示。有効時だけ保持する。 */
    DatabaseAlertDisplayController *databaseAlertDisplayController;

    /** 通常版M1・M5・H1の保存済みM5観測表示。有効時だけ保持する。 */
    M5ObservationDisplayController *m5ObservationDisplayController;

    /** 現在値と保存値を切り替える、単一のエリオットパネル。 */
    DrawElliotPanel *elliotPanel;

    /** 初回の稼働中イベントで旧世代のDB描画を回収する場合true。 */
    bool databaseAlertCleanupPending;

    /**
     * 既存の処理時間表示を反映し、完了Timerの計測を保存する。
     * 診断表示は次のTimerへ反映し、自己計測のための二重描画は行わない。
     *
     * @param fromEntryTick Timer入口の単調増加ミリ秒
     * @param fromStartMicroseconds Timer入口の単調増加マイクロ秒
     * @param fromLabelMicroseconds 先に実行した更新診断ラベルの反映マイクロ秒
     * @param fromAnalysisExecuted 分析試行を含む場合true
     */
    void completeTimerTiming(ulong fromEntryTick, ulong fromStartMicroseconds,
            ulong fromLabelMicroseconds, bool fromAnalysisExecuted) {
        ulong labelStartMicroseconds = GetMicrosecondCount();
        this.chartController.endProcessingTimeUpdateBatch();
        ulong endMicroseconds = GetMicrosecondCount();
        ulong endTick = GetTickCount64();
        ulong labelMicroseconds = fromLabelMicroseconds
            + endMicroseconds - labelStartMicroseconds;
        this.updateTimingStats.recordTimer(fromEntryTick, endTick,
            endMicroseconds - fromStartMicroseconds, labelMicroseconds, fromAnalysisExecuted);
        if (this.updateTimingStats.hasTimerGap()) {
            this.chartController.recordSlowOperation(stageTimerGap,
                this.updateTimingStats.getTimerGapMilliseconds() * 1000);
        }

        this.logTimingDiagnostics(endTick);
        this.chartController.flushSlowOperationDiagnostics();
    }

    /**
     * 完了Timerの診断を最大60秒に1回だけINFOへ記録する。
     * gapは通常のタイマー待ち・診断ログ出力なども含み、純粋な他処理待ちとは区別する。
     *
     * @param fromCurrentTick 今回Timerの計測終了時刻
     */
    void logTimingDiagnostics(ulong fromCurrentTick) {
        if (!this.timingDiagnostics.isDue(fromCurrentTick, this.timerMode)) {
            return;
        }

        ulong logStartMicroseconds = this.chartController.startSlowOperation();
        this.timingDiagnostics.record(fromCurrentTick);
        this.logger.info(__FUNCTION__, this.timingDiagnostics.build(this.updateTimingStats));
        this.chartController.completeSlowOperation(stageLogOutput, logStartMicroseconds);
    }

    /**
     * 各責務のControllerを作成する。
     *
     * @return すべて初期化できた場合true
     */
    bool createControllers() {
        this.analysisController = new ElliotAnalysisController();

        if (this.analysisController == NULL
                || !this.analysisController.initialize(
                    this.marketContext,
                    this.config,
                    this.timerMode
                )) {
            return false;
        }

        this.alertController = new Mtf3In3AlertController();

        if (this.alertController == NULL
                || !this.alertController.initialize(
                    this.marketContext,
                    this.config
                )) {
            return false;
        }

        this.alertController.setTesterProgress(GetPointer(this.testerProgress));
        this.chartController = new ElliotChartController();

        if (this.chartController == NULL
                || !this.chartController.initialize(
                    this.marketContext,
                    this.analysisController.getOscillatorHandlePool(),
                    (int)this.config.elliotHigherTimeFrameDisplayCount,
                    this.config.currencyStrengthRankPanelXDistance,
                    this.config.elliotParentInfoVisible,
                    this.config.elliotParentDisplayRange
                )) {
            return false;
        }

        this.currencyStrengthController =
            new CurrencyStrengthPairRankController();

        if (this.currencyStrengthController == NULL) {
            return false;
        }

        this.currencyStrengthController.initialize(
            this.marketContext,
            this.config
        );

        return this.initializeRankDeltaBand() && this.analysisController.initializeOutput();
    }

    /**
     * 通常チャートとビジュアルテスターの表示に限り、順位差帯の履歴と描画を用意する。
     */
    bool initializeRankDeltaBand() {
        if (!this.config.currencyStrengthEnabled || !this.config.currencyStrengthRankDeltaBandVisible
                || (!this.timerMode && !MQLInfoInteger(MQL_VISUAL_MODE))) {
            return true;
        }

        string baseCurrency = SymbolInfoString(this.marketContext.symbolName, SYMBOL_CURRENCY_BASE);
        string quoteCurrency = SymbolInfoString(this.marketContext.symbolName, SYMBOL_CURRENCY_PROFIT);
        if (baseCurrency == "" || quoteCurrency == "" || baseCurrency == quoteCurrency) {
            return true;
        }

        this.rankDeltaBandHistory = new ZigZagElliotRankDeltaBandHistory(
            this.config.currencyStrengthDatabaseFileName, this.config.currencyStrengthDatabaseSplitByYear,
            this.config.currencyStrengthDatabaseUseCommonFolder, this.config.currencyStrengthDatabaseProfile,
            this.config.currencyStrengthVoteWeightMode, !this.timerMode, baseCurrency, quoteCurrency,
            this.config.currencyStrengthRefreshSeconds);
        string suffix = StringFormat("%I64u", GetMicrosecondCount());
        this.rankDeltaRibbon = new DrawCurrencyStrengthRankDeltaRibbon(ChartID(), suffix, baseCurrency, quoteCurrency);

        return this.rankDeltaBandHistory != NULL && this.rankDeltaRibbon != NULL;
    }

    /**
     * 表示範囲の変更や描画失敗を確認する。履歴のDB取得は行わない。
     */
    void drawRankDeltaBand() {
        if (this.chartRedrawSchedule.isPending()) {
            return;
        }

        if (this.rankDeltaRibbon == NULL || this.rankDeltaBandHistory == NULL) {
            return;
        }

        this.lastRankDeltaBandCheck = GetTickCount64();
        this.rankDeltaBandMouseMove.acquire(ChartID());
        this.rankDeltaRibbon.draw(this.rankDeltaBandHistory);
    }

    /**
     * 分析対象の価格系列が準備済みか判定する。
     *
     * 未同期の時間足だけ価格系列の取得を再要求し、次回実行へ持ち越す。
     *
     * @return 分析データが準備済みの場合true
     */
    bool isAnalysisDataReady() {
        return this.historyReadiness.isReady(this.logger);
    }

    /**
     * 通貨強弱パネルの再描画要求を処理終了まで保留する。
     */
    void beginCurrencyStrengthRedrawBatch() {
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.beginRedrawBatch();
        }
    }

    /**
     * 通貨強弱パネルとチャートの再描画要求をまとめて反映する。
     *
     * @param fromForceRedraw パネル以外の変更でも再描画する場合true。
     */
    void endCurrencyStrengthRedrawBatch(bool fromForceRedraw = false) {
        ulong startMicroseconds = 0;
        if (this.chartController != NULL) {
            startMicroseconds = this.chartController.startSlowOperation();
        }

        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.endRedrawBatch(fromForceRedraw);
        } else if (fromForceRedraw) {
            DrawChartRedrawBatch::request(0);
        }

        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(stageRedraw, startMicroseconds);
        }
    }

    /**
     * 分析・アラート描画後にDBラベルを更新し、固定パネルを最後に一度だけ手前へ戻す。
     * 分析開始時から保留した再描画要求もここでまとめて反映する。
     */
    void completeAnalysisDraw(const datetime fromBarTime) {
        if (this.databaseAlertDisplayController != NULL) {
            ulong displayStartMicroseconds = GetMicrosecondCount();
            this.databaseAlertDisplayController.update(fromBarTime, TimeCurrent(), AccountInfoString(ACCOUNT_SERVER));
            if (this.chartController != NULL) {
                this.chartController.completeSlowOperation(stageAlertDatabaseDisplay, displayStartMicroseconds);
            }
        }

        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.redrawOnTop();
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.redraw();
        }

        if (this.elliotPanel != NULL) {
            this.elliotPanel.requestBringToFront();
        }

        this.updateElliotPanelLive();
        if (this.elliotPanel != NULL && this.elliotPanel.isSavedMode()) {
            this.elliotPanel.draw();
        }

        this.endCurrencyStrengthRedrawBatch(!Util::isStrategyTester());
    }

    /**
     * 計算済みの最新値をパネルの現在用キャッシュへ渡す。保存表示は変更しない。
     */
    void updateElliotPanelLive() {
        if (this.elliotPanel == NULL || this.analysisController == NULL
                || this.currencyStrengthController == NULL) {
            return;
        }

        CurrencyStrengthExecutionInfo strength = this.currencyStrengthController.getExecutionInfo();
        ElliotPanelData data;
        if (ZigZagElliotLivePanelBuilder::build(this.analysisController.getElliotAll(), strength,
                this.config, this.marketContext.timeFrame, this.liveJpyConversion, data)) {
            ElliotPanelComparisonData comparison;
            if (this.alertController != NULL) {
                this.alertController.copyPanelComparison(this.analysisController.getElliotAll(), comparison);
            }

            this.elliotPanel.updateLiveComparison(comparison);
            this.elliotPanel.updateLive(data);
        }
    }

    /**
     * 分析失敗後に判定時比較を残さず、最新の通常表示へ戻す。
     */
    void invalidateElliotPanelComparison() {
        if (this.alertController != NULL) {
            this.alertController.clearPanelComparison();
        }

        if (this.elliotPanel != NULL) {
            ElliotPanelComparisonData comparison;
            comparison.reason = "通常の波動分析が完了していないため、比較表示を解除しました。";
            this.elliotPanel.updateLiveComparison(comparison);
            this.elliotPanel.draw();
        }
    }

    /**
     * 処理済みクリックだけで待機時間を延長する。閉じたパネルや現在表示では解除する。
     */
    void recordSavedPanelInteraction() {
        if (this.elliotPanel != NULL && this.elliotPanel.isVisible() && this.elliotPanel.isSavedMode()) {
            this.panelIdleReturn.recordInteraction(GetTickCount64());
        } else {
            this.panelIdleReturn.reset();
        }
    }

    /**
     * 無操作期限を過ぎ、現在データが準備できた場合だけ「現在へ」と同じ経路で復帰する。
     */
    void restoreLivePanelIfDue() {
        if (this.elliotPanel == NULL || !this.elliotPanel.isVisible() || !this.elliotPanel.isSavedMode()) {
            this.panelIdleReturn.reset();

            return;
        }

        if (!this.panelIdleReturn.isDue(GetTickCount64(), this.config.savedPanelAutoReturnSeconds)
                || !this.elliotPanel.canReturnToLive()) {
            return;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        ZigZagElliotPanelInteraction::onObjectClick(this.elliotPanel.getObjectPrefix() + "Live", this.elliotPanel,
            this.databaseAlertDisplayController, this.m5ObservationDisplayController, this.chartController);
        this.panelIdleReturn.reset();
    }

    /**
     * 固定パネルを最前面へ戻してチャートを再描画する。
     */
    void completeRedraw() {
        this.beginCurrencyStrengthRedrawBatch();

        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.redraw(TimeCurrent());
        }

        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.redrawOnTop();
        }

        if (this.elliotPanel != NULL) {
            this.elliotPanel.requestBringToFront();
        }

        this.endCurrencyStrengthRedrawBatch(true);
    }

    /**
     * DB表示の設定・履歴準備によらず、単独稼働を確認して旧世代のアラートとパネルを回収する。
     */
    void prepareDatabaseAlertDisplay() {
        if (!this.databaseAlertCleanupPending) {
            return;
        }

        string keepPrefix = "";
        if (this.databaseAlertDisplayController != NULL) {
            keepPrefix = this.databaseAlertDisplayController.getObjectPrefix();
        }

        bool alertsCleaned = DatabaseAlertDisplayController::cleanupOrphanedObjects(true, keepPrefix);
        string panelPrefix = "";
        if (this.elliotPanel != NULL) {
            panelPrefix = this.elliotPanel.getOwnerPrefix();
        }

        bool panelsCleaned = ZigZagElliotObjectCleanup::clearOrphanedPanels(true, panelPrefix);
        if (alertsCleaned && panelsCleaned) {
            this.databaseAlertCleanupPending = false;
        }
    }

    /**
     * 初期化失敗や異常終了で残った所有オブジェクトを最終削除する。
     */
    void cleanupOrphanedObjects() {
        ZigZagElliotObjectCleanup::clear();
    }

    /**
     * 分析実行の間隔を現在の単調増加時刻で確認する。
     */
    bool isExecuteTimerElapsed() {
        return this.analysisSchedule.isDue(GetTickCount64());
    }

    /**
     * 更新処理の所要時間と終了状態をチャートへ通知する。
     * 通知後の統計・ラベル更新時間は計測に含めない。
     *
     * @param fromStartMicroseconds 更新開始時の経過マイクロ秒
     * @param fromSucceeded 正常終了として集計する場合true
     * @param fromState 更新内容または再試行状態
     */
    void recordUpdateProcessingTime(ulong fromStartMicroseconds, bool fromSucceeded, string fromState) {
        ulong elapsedMicroseconds = GetMicrosecondCount() - fromStartMicroseconds;

        if (this.timerMode) {
            this.updateTimingStats.finishAttempt(
                GetTickCount64(), elapsedMicroseconds, fromSucceeded, fromState);
        }

        if (this.chartController != NULL) {
            this.chartController.recordProcessingTime(0, elapsedMicroseconds, fromSucceeded, fromState);
        }

        string reason = fromState;
        if (fromSucceeded) {
            reason = "";
        }

        this.logTesterProgress(reason);
    }

    /**
     * 既存イベントの終了状態をINFOへ出力する。待機状態は表示だけで判定を変更しない。
     */
    void logTesterProgress(string fromReason) {
        if (this.timerMode) {
            return;
        }

        bool warmingUp = this.historyReadiness.isWarmingUp();
        if (!warmingUp && fromReason == "" && this.config.currencyStrengthEnabled
                && this.config.currencyStrengthEntryFilterEnabled && this.currencyStrengthController != NULL) {
            CurrencyStrengthExecutionInfo executionInfo = this.currencyStrengthController.getExecutionInfo();
            bool ranksReady = executionInfo.isExactM5Bar();
            if (this.marketContext.timeFrame == PERIOD_M1) {
                ranksReady = executionInfo.isExactMediumShortM5Bar();
            }

            if (!ranksReady) {
                fromReason = "通貨強弱未取得・対象時刻不一致（当該足は判定済み）";
            }
        }

        string message = this.testerProgress.update(GetTickCount64(), TimeCurrent(),
            this.lastProcessedBarTime, warmingUp, fromReason, this.historyReadiness.getProgressDetails());
        if (message != "") {
            this.logger.info(__FUNCTION__, message);
        }
    }

    /**
     * 分析未完了の終了処理。保留描画を解除してから失敗状態を計測・通知する。
     */
    void finishPendingUpdate(const ulong fromStarted, const string fromState) {
        this.endCurrencyStrengthRedrawBatch();
        this.recordUpdateProcessingTime(fromStarted, false, fromState);
    }

    /**
     * 描画完了後の待機状態を通知し、その後に元の呼出元名で終了ログを記録する。
     */
    void finishDeferredUpdate(const ulong fromStarted, const string fromState, const string fromMethod) {
        this.recordUpdateProcessingTime(fromStarted, false, fromState);
        LogUtil::printMethodEnd(this.logger, fromMethod, false);
    }

    /**
     * 分析後の表示を反映し、成功と待機で従来のログ・計測順序を維持する。
     * completeAnalysisDrawが通貨強弱の保留描画も解除する。
     */
    void finishDrawnUpdate(const datetime fromBarTime, const ulong fromStarted,
            const bool fromSucceeded, const string fromState, const string fromMethod) {
        this.completeAnalysisDraw(fromBarTime);
        if (!fromSucceeded) {
            this.finishDeferredUpdate(fromStarted, fromState, fromMethod);

            return;
        }

        LogUtil::printMethodEnd(this.logger, fromMethod, true);
        this.recordUpdateProcessingTime(fromStarted, true, fromState);
    }

    /**
     * 通貨強弱更新、Elliott分析、描画および新規バー処理を実行する。
     *
     * テスターでは表示足の処理済みバーをスキップする。データ準備または
     * 分析に失敗した場合は処理済み時刻を更新せず、同一バーで再試行する。
     *
     * @param fromAnalysisDataReady 同じイベント内でデータ準備確認済みの場合true
     */
    void execute(bool fromAnalysisDataReady = false) {
        ulong processingStartMicroseconds = GetMicrosecondCount();
        datetime analysisStartBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (analysisStartBarTime == 0) {
            this.recordUpdateProcessingTime(processingStartMicroseconds, false, "準備中");

            return;
        }

        if (!this.timerMode && this.lastProcessedBarTime == analysisStartBarTime) {
            this.logTesterProgress("");
            return;
        }

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        this.beginCurrencyStrengthRedrawBatch();

        this.updateCurrencyStrengthForAnalysis();

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();
        long startTime = 0;

        if (isDebugOutputEnabled) {
            startTime = GetTickCount();
            this.logger.debug(
                __FUNCTION__,
                StringFormat(
                    "▼▼▼▼▼　Start Time: %s (MS: %d)",
                    TimeToString(TimeCurrent(), TIME_SECONDS),
                    startTime
                )
            );
        }

        if (!this.prepareAnalysisUpdate(fromAnalysisDataReady, processingStartMicroseconds)) {
            return;
        }

        CurrencyStrengthExecutionInfo executionInfo =
            this.currencyStrengthController.getExecutionInfo();

        // 初回の対象M5を分析前に固定し、分析中に枠を跨いでも判定時刻をずらさない。
        this.currencyStrengthWaitState.prepare(this.config.isGapDirectionEnabled(this.marketContext.timeFrame),
            analysisStartBarTime, this.lastProcessedBarTime, executionInfo);

        datetime analysisEndBarTime = this.analyzeAndDrawUpdate(executionInfo,
            processingStartMicroseconds, isDebugOutputEnabled, startTime, __FUNCTION__);
        if (analysisEndBarTime == 0) {
            return;
        }

        this.processAnalyzedBar(analysisStartBarTime, analysisEndBarTime,
            executionInfo, processingStartMicroseconds, __FUNCTION__);
    }

    /**
     * 分析前の通貨強弱取得と既存の区間計測を実行する。
     */
    void updateCurrencyStrengthForAnalysis() {
        if (this.currencyStrengthController != NULL) {
            ulong strengthStartMicroseconds = GetMicrosecondCount();
            this.currencyStrengthController.update();
            if (this.chartController != NULL) {
                this.chartController.completeSlowOperation(stageStrengthUpdate, strengthStartMicroseconds);
            }
        }
    }

    /**
     * 依存オブジェクトと履歴準備を確認し、未準備なら今回の更新を終了する。
     * @param fromAnalysisDataReady 同じイベント内の準備確認を再利用する場合true。
     * @param fromStarted 今回の更新計測の起点。
     */
    bool prepareAnalysisUpdate(const bool fromAnalysisDataReady, const ulong fromStarted) {
        if (this.analysisController == NULL
                || this.currencyStrengthController == NULL) {
            this.finishPendingUpdate(fromStarted, "準備中");

            return false;
        }

        if (!fromAnalysisDataReady && !this.isAnalysisDataReady()) {
            this.finishPendingUpdate(fromStarted, "準備中");

            return false;
        }

        return true;
    }

    /**
     * 波動分析・JPY換算・描画を順に実行し、分析後の現在足時刻を返す。
     * @return 分析または足時刻取得失敗時は終了処理を済ませて0。
     */
    datetime analyzeAndDrawUpdate(CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const ulong fromStarted, const bool fromDebugEnabled,
            const long fromDebugStart, const string fromMethod) {
        ulong analysisStartMicroseconds = GetMicrosecondCount();
        this.liveJpyConversion.clear();
        bool analysisSucceeded = this.analysisController.analyze(fromExecutionInfo, this.analysisSchedule.getIntervalSeconds());
        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(stageElliotAnalysis, analysisStartMicroseconds);
        }

        if (!analysisSucceeded) {
            this.invalidateElliotPanelComparison();
            this.logger.info(
                fromMethod,
                "Elliott analysis is not ready. retry on next execution."
            );
            LogUtil::printMethodEnd(this.logger, fromMethod, false);

            this.finishPendingUpdate(fromStarted, "再試行");

            return 0;
        }

        ElliotAll *elliotAll =
            this.analysisController.getElliotAll();

        datetime analysisEndBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (analysisEndBarTime == 0) {
            this.invalidateElliotPanelComparison();
            this.finishPendingUpdate(fromStarted, "再試行");

            return 0;
        }

        JpyPipConversionCapture::capture(this.marketContext.symbolName, this.liveJpyConversion);

        if (this.chartController != NULL) {
            this.chartController.drawAll(elliotAll);
        }

        if (fromDebugEnabled) {
            long endTime = GetTickCount();
            long elapsedTime = endTime - fromDebugStart;
            this.logger.debug(
                fromMethod,
                StringFormat(
                    "　　　　　　　End Time: %s (MS: %d)",
                    TimeToString(TimeCurrent(), TIME_SECONDS),
                    endTime
                )
            );
            this.logger.debug(
                fromMethod,
                StringFormat(
                    "▲▲▲▲▲　Total Elapsed Time: %d ms (%.3f seconds)",
                    elapsedTime,
                    (double)elapsedTime / 1000.0
                )
            );
        }

        return analysisEndBarTime;
    }

    /**
     * 分析前後の足・順位対象時刻を確認し、新しい足だけCSV・アラートへ渡す。
     * 処理済み足の確定位置と、順位待機・期限終了時の扱いを維持する。
     */
    void processAnalyzedBar(const datetime fromStartBarTime, const datetime fromCurrentBarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const ulong fromStarted, const string fromMethod) {
        ElliotAll *elliotAll = this.analysisController.getElliotAll();

        if (this.lastProcessedBarTime == fromCurrentBarTime) {
            this.finishDrawnUpdate(fromCurrentBarTime, fromStarted, true, "通常更新", fromMethod);

            return;
        }

        if (this.config.isGapDirectionEnabled(this.marketContext.timeFrame)) {
            datetime evaluationTime = TimeCurrent();
            if (evaluationTime <= 0) {
                evaluationTime = fromCurrentBarTime;
            }

            datetime evaluationM5Time = (datetime)((long)evaluationTime - (long)evaluationTime % 300);
            if (fromStartBarTime != fromCurrentBarTime
                    || (fromExecutionInfo.targetM5BarTime > 0
                        && fromExecutionInfo.targetM5BarTime != evaluationM5Time)) {
                this.finishDrawnUpdate(fromCurrentBarTime, fromStarted, false, "順位更新待ち", fromMethod);

                return;
            }

            if (this.deferGapDirectionAlert(fromCurrentBarTime, evaluationM5Time, fromExecutionInfo)) {
                this.completeAnalysisDraw(fromCurrentBarTime);
                string state = "順位データ待ち";
                if (this.lastProcessedBarTime == fromCurrentBarTime) {
                    state = "順位待機期限終了";
                }

                this.finishDeferredUpdate(fromStarted, state, fromMethod);

                return;
            }
        }

        if (!this.timerMode) {
            this.analysisController.writeCsv();
        }

        this.logger.debug(fromMethod, "exec EA!!!");

        if (this.alertController != NULL) {
            bool showM1Background = this.chartController != NULL && this.chartController.isM1EntryBackgroundEnabled();
            this.alertController.setPanelJpyConversion(this.liveJpyConversion);
            M1EntryBackgroundResult background = this.alertController.execute(elliotAll, showM1Background);
            if (showM1Background && elliotAll != NULL && elliotAll.elliotCurrent != NULL) {
                this.chartController.updateM1EntryBackground(elliotAll.elliotCurrent.currentOhlcBarTime,
                    background.isBuy, background.isPreparing, background.isEntry);
            }
        }

        this.lastProcessedBarTime = fromCurrentBarTime;
        this.finishDrawnUpdate(fromCurrentBarTime, fromStarted, true, "新しい足", fromMethod);
    }

    /**
     * 必要な期間のデータ待ちだけを同じM5枠内で再確認し、M15の途中枠へ判定をずらさない。
     * 方向不明や不一致は判定済みとして通常のアラート経路へ渡す。
     *
     * @return データ待ち、または待機枠を過ぎて今回の足を見送った場合true。
     */
    bool deferGapDirectionAlert(const datetime fromChartBarTime, const datetime fromM5BarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo) {
        ENUM_CURRENCY_STRENGTH_WAIT_RESULT result = this.currencyStrengthWaitState.evaluate(
            fromChartBarTime, fromM5BarTime, fromExecutionInfo,
            this.config.isLongMediumGapDirectionEnabled(this.marketContext.timeFrame),
            this.config.isMediumShortGapDirectionEnabled(this.marketContext.timeFrame));
        if (result == CURRENCY_STRENGTH_WAIT_EXPIRED) {
            this.lastProcessedBarTime = fromChartBarTime;
        }

        return result != CURRENCY_STRENGTH_WAIT_READY;
    }

    /**
     * M5保存情報の取得・整形・描画全体を、更新省略と失敗も含めて計測する。
     */
    void updateM5ObservationDisplay(bool fromViewChanged = false) {
        if (this.chartRedrawSchedule.isPending() && !fromViewChanged) {
            return;
        }

        if (this.m5ObservationDisplayController == NULL) {
            return;
        }

        ulong startMicroseconds = GetMicrosecondCount();
        this.m5ObservationDisplayController.update(fromViewChanged);
        string timing = this.m5ObservationDisplayController.completeUpdateTiming(GetMicrosecondCount(), GetTickCount64());
        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(stageM5ObservationUpdate, startMicroseconds);
        }
        if (timing != "") {
            ulong logStartMicroseconds = GetMicrosecondCount();
            this.logger.info(__FUNCTION__, timing);
            if (this.chartController != NULL) {
                this.chartController.completeSlowOperation(stageLogOutput, logStartMicroseconds);
            }
        }
    }

    /**
     * 最新の表示範囲で保存表示・順位帯・通貨強弱・波動をまとめて更新する。
     * テスターとタイマー代替時は画面変更イベントから即時実行する。
     */
    void processChartChange() {
        this.updateM5ObservationDisplay(true);
        this.prepareDatabaseAlertDisplay();
        if (this.chartController == NULL || this.analysisController == NULL) {
            return;
        }

        ulong startMicroseconds = this.chartController.startSlowOperation();
        this.beginCurrencyStrengthRedrawBatch();
        this.drawRankDeltaBand();
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.reposition();
        }

        bool isRedrawn = this.chartController.onChartChange(this.analysisController.getElliotAll());
        if (isRedrawn || this.databaseAlertDisplayController != NULL || this.elliotPanel != NULL) {
            this.completeRedraw();
        }

        this.endCurrencyStrengthRedrawBatch();
        this.chartController.completeSlowOperation(stageChartEvent, startMicroseconds);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
