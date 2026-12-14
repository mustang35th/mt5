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
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthWaitState.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotAnalysisDebugTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotHistoryReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotPanelIdleReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfigValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotEventTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotLivePanelBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotPanelInteraction.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTimingDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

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
        this.databaseAlertDisplayController = NULL;
        this.m5ObservationDisplayController = NULL;
        this.elliotPanel = NULL;
        this.databaseAlertCleanupPending = true;
        this.analysisController = NULL;
        this.chartController = NULL;
        this.alertController = NULL;
        this.timerMode = true;
        this.chartChangeBatchingEnabled = false;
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
        if (!this.validateInitializationSettings(__FUNCTION__)) {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.historyReadiness.initialize(this.marketContext, this.timerMode)) {
            this.logger.error(
                __FUNCTION__,
                "failed to build analysis timeframe range"
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.initializeDatabaseAlertDisplay() || !this.initializeObservationDisplay()) {
            return INIT_PARAMETERS_INCORRECT;
        }

        SymbolSelect(this.marketContext.symbolName, true);

        if (!this.initializeTimer()) {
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

        if (!this.createElliotPanel()) {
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
                this.requestChartChange();
                break;
            case CHARTEVENT_OBJECT_DRAG:
            case CHARTEVENT_OBJECT_CHANGE:
                if (this.chartController != NULL) {
                    this.chartController.invalidateWaveObject(fromObjectName);
                }
                break;
            case CHARTEVENT_MOUSE_MOVE:
                this.processMouseMove(fromMouseX, fromMouseY);
                break;
            case CHARTEVENT_OBJECT_CLICK:
                this.processObjectClick(fromObjectName);
                break;
            default:
                this.prepareDatabaseAlertDisplay();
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
        // 通常チャートはタイマーで保存観測を更新する。テスターは価格の進行に合わせる。
        if (this.timerMode) {
            this.prepareDatabaseAlertDisplay();
        } else {
            this.updateSavedDisplays();
        }

        if (this.chartController == NULL) {
            return fromRatesTotal;
        }

        ulong calculateStartMicroseconds = this.chartController.startSlowOperation();
        ZigZagElliotProcessingBatch processingBatch(this.chartController);

        bool isAnalysisDataReady = false;

        if (this.historyReadiness.isWarmingUp()) {
            isAnalysisDataReady = this.isAnalysisDataReady();

            if (!isAnalysisDataReady) {
                this.logTesterProgress("価格履歴待ち");

                // 表示バッファが未計算の間は処理済みとして返さない。
                return 0;
            }
        }

        this.chartController.updateOnCalculate(
            this.timerMode, fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);

        if (this.timerMode) {
            this.chartController.drawBidAsk();
            processingBatch.finish();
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
        if (!this.chartRedrawSchedule.resolveTimerTasks(timerEntryTick, this.chartChangeBatchingEnabled, tasks)) {
            return;
        }

        this.normalTimerEvent = tasks.timerUpdateDue;
        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        this.eventTiming.beginTimer(tasks.chartChangeDue);
        // 画面変更時はprocessChartChangeで最新範囲を反映するため、通常更新と重ねない。
        bool deferredWaves = false;
        if (tasks.chartChangeDue) {
            bool analysisDue = false;
            if (tasks.timerUpdateDue && this.analysisController != NULL) {
                this.analysisSchedule.prepare(this.marketContext.timeFrame);
                analysisDue = this.analysisSchedule.isDue(GetTickCount64())
                    && this.analysisController.canHoldChartResult();
            }

            deferredWaves = this.processChartChange(analysisDue);
            this.eventTiming.markTimer(timerChartChange);
        } else if (tasks.timerUpdateDue) {
            this.updateSavedDisplays();
        }

        if (tasks.timerUpdateDue) {
            this.executeTimerUpdate(timerEntryTick, timerStartMicroseconds, drawBatch, deferredWaves);
        } else {
            drawBatch.finish();
            this.eventTiming.markTimer(timerPanel);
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
        EventKillTimer();
        this.chartChangeBatchingEnabled = false;
        this.chartRedrawSchedule.reset(0);

        this.rankDeltaBand.destroy();
        this.releaseSavedDisplays();
        this.releaseAlertAndChart();
        this.releaseStrengthAndAnalysis();

        this.cleanupOrphanedObjects();

        this.databaseAlertCleanupPending = true;
        this.analysisSchedule.reset(this.analysisSchedule.getIntervalSeconds());
        this.resetRuntimeState();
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

    /** 順位差増減帯の履歴と描画制御。 */
    ZigZagElliotRankDeltaBandController rankDeltaBand;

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

    /** 通常更新とテスターで共有する処理済み足の状態。 */
    ElliotBarProcessingState barProcessingState;

    /** 通貨強弱取得側と同じ設定で判定待ちの期間を決める。 */
    CurrencyStrengthGapRequirements gapRequirements;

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
     * 共有パネルを参照する保存M5観測とDBアラートの表示を先に解放する。
     */
    void releaseSavedDisplays() {
        if (this.m5ObservationDisplayController != NULL) {
            delete this.m5ObservationDisplayController;
            this.m5ObservationDisplayController = NULL;
        }

        if (this.databaseAlertDisplayController != NULL) {
            delete this.databaseAlertDisplayController;
            this.databaseAlertDisplayController = NULL;
        }
    }

    /**
     * アラートとチャートを解放してから、両者の表示に使う共有パネルを解放する。
     */
    void releaseAlertAndChart() {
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
    }

    /**
     * 通貨強弱を解放し、チャートが参照していた分析用ハンドルを最後に解放する。
     */
    void releaseStrengthAndAnalysis() {
        if (this.currencyStrengthController != NULL) {
            delete this.currencyStrengthController;
            this.currencyStrengthController = NULL;
        }

        if (this.analysisController != NULL) {
            delete this.analysisController;
            this.analysisController = NULL;
        }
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
        this.gapRequirements.reset();
        this.currencyStrengthWaitState.reset();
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
        ulong auxiliaryMicroseconds = this.updateTimerAuxiliary(fromEntryTick);
        this.eventTiming.markTimer(timerAuxiliary);
        bool analysisAttempted = this.executeTimerAnalysisIfDue(fromEntryTick, auxiliaryMicroseconds, fromDeferredWaves);
        this.eventTiming.markTimer(timerUpdate);

        ulong labelStartMicroseconds = GetMicrosecondCount();
        this.chartController.updateTimingStatus(
            this.updateTimingStats, this.analysisSchedule.getIntervalSeconds(), GetTickCount64());
        ulong labelMicroseconds = GetMicrosecondCount() - labelStartMicroseconds;

        if (!analysisAttempted && this.analysisController != NULL
                && this.chartController.updateIdle(this.analysisController.getElliotAll())) {
            this.completeRedraw();
        }

        this.eventTiming.markTimer(timerStatus);
        fromDrawBatch.finish();
        this.eventTiming.markTimer(timerPanel);

        this.completeTimerTiming(fromEntryTick, fromStarted, labelMicroseconds, analysisAttempted, processingBatch);
        this.eventTiming.markTimer(timerDiagnostics);
    }

    /**
     * 通常タイマーのチャート補助表示と、更新時刻を迎えた順位帯を描画する。
     *
     * @return 分析試行の診断へ渡す補助表示の所要時間（マイクロ秒）。
     */
    ulong updateTimerAuxiliary(const ulong fromEntryTick) {
        ulong auxiliaryStartMicroseconds = GetMicrosecondCount();
        this.chartController.updateOnTimer(this.timerMode);
        this.rankDeltaBand.onTimer(fromEntryTick, this.chartRedrawSchedule.isPending());

        return GetMicrosecondCount() - auxiliaryStartMicroseconds;
    }

    /**
     * 補助表示の更新後に分析時刻を確認し、試行開始を記録してから分析する。
     *
     * @return 分析結果の成否にかかわらず、今回のタイマーで分析を試行した場合はtrue。
     */
    bool executeTimerAnalysisIfDue(const ulong fromEntryTick, const ulong fromAuxiliaryMicroseconds,
            const bool fromDeferredWaves) {
        this.analysisSchedule.prepare(this.marketContext.timeFrame);
        if (!fromDeferredWaves && !this.analysisSchedule.isDue(GetTickCount64())) {
            return false;
        }

        // 再試行の予約を解除する前に、今回の遅延計測に使う待機秒数を確定する。
        int intervalSeconds = this.analysisSchedule.getIntervalSeconds();
        this.analysisSchedule.recordAttempt(GetTickCount64());
        this.updateTimingStats.beginAttempt(fromEntryTick, this.analysisSchedule.getLastAttemptTick(),
            intervalSeconds, fromAuxiliaryMicroseconds);
        if (fromDeferredWaves) {
            this.analysisController.holdChartResult();
        }

        bool drawn = this.execute();
        if (fromDeferredWaves) {
            this.analysisController.finishChartResult(drawn);
            if (!drawn) {
                this.eventTiming.markTimer(timerUpdate);
                this.chartController.redrawDeferredWaves(this.analysisController.getElliotAll());
                this.completeRedraw();
                this.eventTiming.markTimer(timerChartChange);
            }
        }

        return true;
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
     */
    void completeTimerTiming(ulong fromEntryTick, ulong fromStartMicroseconds,
            ulong fromLabelMicroseconds, bool fromAnalysisExecuted, ZigZagElliotProcessingBatch &fromBatch) {
        ulong labelStartMicroseconds = GetMicrosecondCount();
        fromBatch.finish();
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
     * 対象時間足で保存アラートの表示が有効な場合だけ初期化する。
     */
    bool initializeDatabaseAlertDisplay() {
        if (this.config.databaseAlertDisplayEnabled
                && ZigZagElliotConfig::supportsDatabaseAlertDisplay(this.marketContext.timeFrame)) {
            this.databaseAlertDisplayController = new DatabaseAlertDisplayController();
            if (this.databaseAlertDisplayController == NULL
                    || !this.databaseAlertDisplayController.initialize(this.marketContext, this.config)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 対象時間足で保存M5観測の表示が有効な場合だけ初期化する。
     */
    bool initializeObservationDisplay() {
        if (this.config.m5ObservationDisplayEnabled
                && ZigZagElliotConfig::supportsM5ObservationDisplay(this.marketContext.timeFrame)) {
            this.m5ObservationDisplayController = new M5ObservationDisplayController();
            if (this.m5ObservationDisplayController == NULL
                    || !this.m5ObservationDisplayController.initialize(this.marketContext, this.config)) {
                this.logger.error(__FUNCTION__, "M5 observation display settings are invalid");
                return false;
            }
        }

        return true;
    }

    /**
     * 通常時の描画・分析タイマーとビジュアルテスターの自動復帰タイマーを設定する。
     */
    bool initializeTimer() {
        if (this.timerMode) {
            this.analysisSchedule.reset(ZZE_TIMER_SECONDS);
            this.analysisSchedule.setLiveSlot(TerminalInfoString(TERMINAL_DATA_PATH), ChartID());
            this.chartRedrawSchedule.reset(GetTickCount64());
            this.chartChangeBatchingEnabled = EventSetMillisecondTimer(ZZE_CHART_CHANGE_MS);
            if (!this.chartChangeBatchingEnabled && !EventSetTimer(this.analysisSchedule.getIntervalSeconds())) {
                this.logger.error(__FUNCTION__, "ZigZagElliot timer initialization failed");

                return false;
            }
        }

        if (!this.timerMode && MQLInfoInteger(MQL_VISUAL_MODE)
                && this.config.savedPanelAutoReturnSeconds > 0 && !EventSetTimer(ZZE_PANEL_TIMER_SECONDS)) {
            this.logger.error(__FUNCTION__, "ZigZagElliot panel timer initialization failed");

            return false;
        }

        return true;
    }

    /**
     * 現在表示と有効な保存表示に同じ波動パネルを接続する。
     */
    void connectElliotPanel() {
        this.chartController.setElliotPanel(this.elliotPanel);
        this.elliotPanel.setSavedAutoReturnSeconds(this.config.savedPanelAutoReturnSeconds);
        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.setPanel(this.elliotPanel);
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.setPanel(this.elliotPanel);
        }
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
        return this.createAnalysisController()
            && this.createAlertController()
            && this.createChartController()
            && this.createStrengthController()
            && this.rankDeltaBand.initialize(this.marketContext.symbolName, this.config, this.timerMode)
            && this.analysisController.initializeOutput();
    }

    /**
     * チャートと共有するハンドルプールを持つ分析処理を先に初期化する。
     */
    bool createAnalysisController() {
        this.analysisController = new ElliotAnalysisController();

        return this.analysisController != NULL
            && this.analysisController.initialize(this.marketContext, this.config, this.timerMode);
    }

    /**
     * アラートの初期化に成功した場合だけテスター進捗を接続する。
     */
    bool createAlertController() {
        this.alertController = new Mtf3In3AlertController();
        if (this.alertController == NULL || !this.alertController.initialize(this.marketContext, this.config)) {
            return false;
        }

        this.alertController.setTesterProgress(GetPointer(this.testerProgress));

        return true;
    }

    /**
     * 初期化済みの分析用ハンドルと表示設定をチャートへ渡す。
     */
    bool createChartController() {
        this.chartController = new ElliotChartController();

        return this.chartController != NULL
            && this.chartController.initialize(
                this.marketContext,
                this.analysisController.getOscillatorHandlePool(),
                (int)this.config.elliotHigherTimeFrameDisplayCount,
                this.config.currencyStrengthRankPanelXDistance,
                this.config.elliotParentInfoVisible,
                this.config.elliotParentDisplayRange
            );
    }

    /**
     * 順位帯の初期化に先立って通貨強弱の取得・表示を準備する。
     */
    bool createStrengthController() {
        this.currencyStrengthController = new CurrencyStrengthPairRankController();
        if (this.currencyStrengthController == NULL) {
            return false;
        }

        this.currencyStrengthController.initialize(this.marketContext, this.config);
        this.gapRequirements = this.currencyStrengthController.getGapRequirements();

        return true;
    }

    /**
     * 共有パネルを生成する。描画の保留と接続は初期化イベント側で行う。
     */
    bool createElliotPanel() {
        this.elliotPanel = new DrawElliotPanel(0,
            "ZzePanel-" + IntegerToString((long)GetMicrosecondCount()) + "-");

        return this.elliotPanel != NULL;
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
     * 分析・アラート描画後にDBラベルを更新し、固定パネルを最後に一度だけ手前へ戻す。
     * 分析開始時から保留した再描画要求もここでまとめて反映する。
     */
    void completeAnalysisDraw(const datetime fromBarTime, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        if (this.databaseAlertDisplayController != NULL) {
            ulong displayStartMicroseconds = this.startSlowOperation();
            this.databaseAlertDisplayController.update(fromBarTime, TimeCurrent(), AccountInfoString(ACCOUNT_SERVER));
            this.completeSlowOperation(stageAlertDatabaseDisplay, displayStartMicroseconds);
        }

        this.restorePanelOrder(true);
        this.updateElliotPanelLive();
        if (this.elliotPanel != NULL && this.elliotPanel.isSavedMode()) {
            this.elliotPanel.draw();
        }

        fromStrengthBatch.finish(!Util::isStrategyTester());
    }

    /**
     * DBアラート描画後に通貨強弱、保存マーカー、波動パネルの順で重なりを戻す。
     * 画面操作時は更新済みの保存マーカーを再描画しない。
     */
    void restorePanelOrder(const bool fromRedrawObservations) {
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.redrawOnTop();
        }

        if (fromRedrawObservations && this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.redraw();
        }

        if (this.elliotPanel != NULL) {
            this.elliotPanel.requestBringToFront();
        }
    }

    /**
     * 計算済みの最新値をパネルの現在用キャッシュへ渡す。保存表示は変更しない。
     */
    void updateElliotPanelLive() {
        if (this.elliotPanel == NULL || this.analysisController == NULL
                || this.currencyStrengthController == NULL) {
            return;
        }

        ElliotAll *elliotAll = this.analysisController.getElliotAll();
        if (elliotAll == NULL) {
            return;
        }

        // 今回の波動分析に渡した順位をそのまま参照する。

        ElliotPanelData data;
        if (ZigZagElliotLivePanelBuilder::build(elliotAll, elliotAll.currencyStrengthExecutionInfo,
                this.config, this.marketContext.timeFrame, this.liveJpyConversion, data)) {
            ElliotPanelComparisonData comparison;
            if (this.alertController != NULL) {
                this.alertController.copyPanelComparison(elliotAll, comparison);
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
     * 表示中の保存パネルだけを自動復帰の対象とし、それ以外では以前の待機を解除する。
     */
    bool prepareSavedPanelIdleReturn() {
        if (this.elliotPanel == NULL || !this.elliotPanel.isVisible() || !this.elliotPanel.isSavedMode()) {
            this.panelIdleReturn.reset();

            return false;
        }

        return true;
    }

    /**
     * 処理済みクリックだけで待機時間を延長する。
     */
    void recordSavedPanelInteraction() {
        if (this.prepareSavedPanelIdleReturn()) {
            this.panelIdleReturn.recordInteraction(GetTickCount64());
        }
    }

    /**
     * 無操作期限を過ぎ、現在データが準備できた場合だけ「現在へ」と同じ経路で復帰する。
     */
    void restoreLivePanelIfDue() {
        if (!this.prepareSavedPanelIdleReturn()) {
            return;
        }

        if (!this.panelIdleReturn.isDue(GetTickCount64(), this.config.savedPanelAutoReturnSeconds)
                || !this.elliotPanel.canReturnToLive()) {
            return;
        }

        ZigZagElliotDrawBatch drawBatch(this.elliotPanel);
        ZigZagElliotPanelInteraction::returnToLive(this.elliotPanel,
            this.m5ObservationDisplayController, this.chartController);
        this.panelIdleReturn.reset();
    }

    /**
     * 固定パネルを最前面へ戻してチャートを再描画する。
     */
    void completeRedraw() {
        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);

        this.redrawFixedLayers();
        strengthBatch.finish(true);
    }

    /**
     * 既存の描画保留区間内でDBアラートと固定パネルの重なり順を戻す。
     * 通貨強弱の描画保留と解除は呼出側で一度だけ行う。
     */
    void redrawFixedLayers() {
        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.redraw(TimeCurrent());
        }

        this.restorePanelOrder(false);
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
     * チャート未接続または遅延計測が無効なら開始時刻の取得を省く。
     */
    ulong startSlowOperation() {
        if (this.chartController == NULL) {
            return 0;
        }

        return this.chartController.startSlowOperation();
    }

    /**
     * チャートが利用できる場合だけ同じ区間の遅延計測を終了する。
     */
    void completeSlowOperation(const SlowOperationTimingStage fromStage, const ulong fromStarted) {
        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(fromStage, fromStarted);
        }
    }

    /**
     * 更新処理の所要時間と終了状態をチャートへ通知する。
     * 通知後の統計・ラベル更新時間は計測に含めない。
     *
     * @param fromStartMicroseconds 更新開始時の経過マイクロ秒
     * @param fromResult 分析更新の終了理由
     */
    void recordUpdateProcessingTime(const ulong fromStartMicroseconds, const ElliotUpdateResult fromResult) {
        ulong elapsedMicroseconds = GetMicrosecondCount() - fromStartMicroseconds;
        bool succeeded = ElliotUpdateStatus::isSuccess(fromResult);
        string state = ElliotUpdateStatus::getText(fromResult);

        if (this.timerMode) {
            this.updateTimingStats.finishAttempt(
                GetTickCount64(), elapsedMicroseconds, succeeded, state);
        }

        if (this.chartController != NULL) {
            this.chartController.recordProcessingTime(processingAnalysis, elapsedMicroseconds, succeeded, state);
        }

        string reason = state;
        if (succeeded) {
            reason = "";
        }

        this.logTesterProgress(reason);
    }

    /**
     * 既存イベントの終了状態をINFOへ出力する。待機状態は表示だけで判定を変更しない。
     */
    void logTesterProgress(const string fromReason) {
        if (this.timerMode) {
            return;
        }

        bool warmingUp = this.historyReadiness.isWarmingUp();
        string reason = this.resolveProgressReason(fromReason, warmingUp);
        string message = this.testerProgress.update(GetTickCount64(), TimeCurrent(),
            this.barProcessingState.getLastProcessedTime(), warmingUp, reason, this.historyReadiness.getProgressDetails());
        if (message != "") {
            this.logger.info(__FUNCTION__, message);
        }
    }

    /**
     * 履歴準備中や終了理由がある場合は元の表示を優先する。
     * 通貨強弱の取得状況は判定済みの足の進捗表示だけに使用する。
     */
    string resolveProgressReason(const string fromReason, const bool fromWarmingUp) const {
        if (fromWarmingUp || fromReason != "" || !this.config.currencyStrengthEnabled
                || !this.config.currencyStrengthEntryFilterEnabled || this.currencyStrengthController == NULL) {
            return fromReason;
        }

        if (!this.currencyStrengthController.hasExactEntryRanks()) {
            return "通貨強弱未取得・対象時刻不一致（当該足は判定済み）";
        }

        return fromReason;
    }

    /**
     * 分析未完了の終了処理。保留描画を解除してから失敗状態を計測・通知する。
     */
    void finishPendingUpdate(const ulong fromStarted, const ElliotUpdateResult fromResult,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        fromStrengthBatch.finish();
        this.recordUpdateProcessingTime(fromStarted, fromResult);
    }

    /**
     * 描画完了後の待機状態を通知し、その後に元の呼出元名で終了ログを記録する。
     */
    void finishDeferredUpdate(const ulong fromStarted, const ElliotUpdateResult fromResult, const string fromMethod) {
        this.recordUpdateProcessingTime(fromStarted, fromResult);
        LogUtil::printMethodEnd(this.logger, fromMethod, false);
    }

    /**
     * 分析後の表示を反映し、成功と待機で従来のログ・計測順序を維持する。
     * completeAnalysisDrawが通貨強弱の保留描画も解除する。
     */
    void finishDrawnUpdate(const datetime fromBarTime, const ulong fromStarted,
            const ElliotUpdateResult fromResult, const string fromMethod, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        this.completeAnalysisDraw(fromBarTime, fromStrengthBatch);
        if (!ElliotUpdateStatus::isSuccess(fromResult)) {
            this.finishDeferredUpdate(fromStarted, fromResult, fromMethod);

            return;
        }

        LogUtil::printMethodEnd(this.logger, fromMethod, true);
        this.recordUpdateProcessingTime(fromStarted, fromResult);
    }

    /**
     * 通貨強弱更新、Elliott分析、描画および新規バー処理を実行する。
     *
     * テスターでは表示足の処理済みバーをスキップする。データ準備または
     * 分析に失敗した場合は処理済み時刻を更新せず、同一バーで再試行する。
     *
     * @param fromAnalysisDataReady 同じイベント内でデータ準備確認済みの場合true
     * @return 分析後の波動描画まで進んだ場合true。アラートの成立とは独立。
     */
    bool execute(bool fromAnalysisDataReady = false) {
        ulong processingStartMicroseconds = GetMicrosecondCount();
        datetime analysisStartBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (analysisStartBarTime == 0) {
            this.recordUpdateProcessingTime(processingStartMicroseconds, updatePreparing);

            return false;
        }

        if (!this.timerMode && this.barProcessingState.isProcessed(analysisStartBarTime)) {
            this.logTesterProgress("");

            return false;
        }

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);

        this.updateCurrencyStrengthForAnalysis();

        ElliotAnalysisDebugTiming debugTiming;
        debugTiming.begin(this.logger, __FUNCTION__);

        if (!this.prepareAnalysisUpdate(fromAnalysisDataReady, processingStartMicroseconds, strengthBatch)) {
            return false;
        }

        CurrencyStrengthExecutionInfo executionInfo =
            this.currencyStrengthController.getExecutionInfo();

        // 初回の対象M5を分析前に固定し、分析中に枠を跨いでも判定時刻をずらさない。
        this.currencyStrengthWaitState.prepare(this.gapRequirements.needsWait(),
            analysisStartBarTime, this.barProcessingState.getLastProcessedTime(), executionInfo);

        datetime analysisEndBarTime = this.analyzeAndDrawUpdate(executionInfo,
            processingStartMicroseconds, __FUNCTION__, strengthBatch);
        if (analysisEndBarTime == 0) {
            return false;
        }

        debugTiming.finish(this.logger, __FUNCTION__);
        this.processAnalyzedBar(analysisStartBarTime, analysisEndBarTime,
            executionInfo, processingStartMicroseconds, __FUNCTION__, strengthBatch);

        return true;
    }

    /**
     * 分析前の通貨強弱取得と既存の区間計測を実行する。
     */
    void updateCurrencyStrengthForAnalysis() {
        if (this.currencyStrengthController != NULL) {
            ulong strengthStartMicroseconds = this.startSlowOperation();
            this.currencyStrengthController.update();
            this.completeSlowOperation(stageStrengthUpdate, strengthStartMicroseconds);
        }
    }

    /**
     * 依存オブジェクトと履歴準備を確認し、未準備なら今回の更新を終了する。
     * @param fromAnalysisDataReady 同じイベント内の準備確認を再利用する場合true。
     * @param fromStarted 今回の更新計測の起点。
     * @param fromStrengthBatch 分析未完了時に解除する再描画の保留。
     */
    bool prepareAnalysisUpdate(const bool fromAnalysisDataReady, const ulong fromStarted,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        if (this.analysisController == NULL
                || this.currencyStrengthController == NULL) {
            this.finishPendingUpdate(fromStarted, updatePreparing, fromStrengthBatch);

            return false;
        }

        if (!fromAnalysisDataReady && !this.isAnalysisDataReady()) {
            this.finishPendingUpdate(fromStarted, updatePreparing, fromStrengthBatch);

            return false;
        }

        return true;
    }

    /**
     * 波動分析・JPY換算・描画を順に実行し、分析後の現在足時刻を返す。
     * @return 分析または足時刻取得失敗時は終了処理を済ませて0。
     */
    datetime analyzeAndDrawUpdate(CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const ulong fromStarted, const string fromMethod, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        this.eventTiming.markTimer(timerUpdate);
        bool analysisSucceeded = this.runWaveAnalysis(fromExecutionInfo);
        this.eventTiming.markTimer(timerAnalysis);
        if (!analysisSucceeded) {
            this.handleAnalysisFailure(fromStarted, fromMethod, true, fromStrengthBatch);

            return 0;
        }

        ElliotAll *elliotAll = this.analysisController.getElliotAll();
        datetime analysisEndBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (analysisEndBarTime == 0) {
            this.handleAnalysisFailure(fromStarted, fromMethod, false, fromStrengthBatch);

            return 0;
        }

        this.eventTiming.markTimer(timerUpdate);
        this.drawAnalyzedWaves(elliotAll);
        this.eventTiming.markTimer(timerWaveDraw);

        return analysisEndBarTime;
    }

    /**
     * 前回の換算値を破棄し、今回の通貨強弱を渡して波動分析を計測する。
     * @return 波動分析が完了した場合true。
     */
    bool runWaveAnalysis(CurrencyStrengthExecutionInfo &fromExecutionInfo) {
        ulong analysisStartMicroseconds = this.startSlowOperation();
        this.liveJpyConversion.clear();
        bool analysisSucceeded = this.analysisController.analyze(fromExecutionInfo, this.analysisSchedule.getIntervalSeconds());
        this.completeSlowOperation(stageElliotAnalysis, analysisStartMicroseconds);

        return analysisSucceeded;
    }

    /**
     * 分析と足時刻の取得が成功したときだけ換算値を固定し、波動を描画する。
     */
    void drawAnalyzedWaves(ElliotAll *fromElliotAll) {
        JpyPipConversionCapture::capture(this.marketContext.symbolName, this.liveJpyConversion);

        if (this.chartController != NULL) {
            this.chartController.drawAll(fromElliotAll);
        }
    }

    /**
     * 分析結果または分析終了時の足時刻が得られない場合に、同じ足を再試行できる状態へ戻す。
     * @param fromAnalysisNotReady 波動分析自体が未完了で、再試行ログを出力する場合true。
     */
    void handleAnalysisFailure(const ulong fromStarted, const string fromMethod, const bool fromAnalysisNotReady,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        this.invalidateElliotPanelComparison();
        if (fromAnalysisNotReady) {
            this.logger.info(fromMethod, "Elliott analysis is not ready. retry on next execution.");
            LogUtil::printMethodEnd(this.logger, fromMethod, false);
        }

        this.finishPendingUpdate(fromStarted, updateRetry, fromStrengthBatch);
    }

    /**
     * 分析前後の足・順位対象時刻を確認し、新しい足だけCSV・アラートへ渡す。
     * 処理済み足の確定位置と、順位待機・期限終了時の扱いを維持する。
     */
    void processAnalyzedBar(const datetime fromStartBarTime, const datetime fromCurrentBarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const ulong fromStarted, const string fromMethod, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        ElliotAll *elliotAll = this.analysisController.getElliotAll();

        bool liveM1 = this.timerMode && this.marketContext.timeFrame == PERIOD_M1;
        bool requireRanks = liveM1 && elliotAll != NULL && elliotAll.isCurrencyStrengthEntryFilterEnabled;
        ElliotUpdateResult result = ElliotBarDecision::resolve(this.barProcessingState.isProcessed(fromCurrentBarTime),
            fromStartBarTime, fromCurrentBarTime, fromExecutionInfo, this.gapRequirements, this.currencyStrengthWaitState,
            liveM1, requireRanks);
        if (result == updateNewBar) {
            if (!this.timerMode) {
                this.analysisController.writeCsv();
            }

            this.logger.debug(fromMethod, "exec EA!!!");
            this.executeNewBarAlert(elliotAll);
            if (liveM1 && this.alertController != NULL && this.alertController.isJudgmentPreparationPending()) {
                result = updateCorrectionWaiting;
            }
        }

        // 未取得・足交代・補正待ちは未処理のまま次回に回す。通常の条件未達は再判定しない。
        if (liveM1 && (result == updateRankDataWaiting || result == updateRankRefreshWaiting
                || result == updateCorrectionWaiting)) {
            this.analysisSchedule.requestM1Retry();
        }

        this.barProcessingState.finish(fromCurrentBarTime, result);
        this.finishDrawnUpdate(fromCurrentBarTime, fromStarted, result, fromMethod, fromStrengthBatch);
    }

    /**
     * 新しい足のアラートを実行し、同じ判定結果をM1・M5背景へ反映する。
     */
    void executeNewBarAlert(ElliotAll *fromElliotAll) {
        if (this.alertController == NULL) {
            return;
        }

        bool showEntryBackground = this.chartController != NULL && this.chartController.isEntryBackgroundEnabled();
        this.alertController.setPanelJpyConversion(this.liveJpyConversion);
        ElliotEntryBackgroundResult background = this.alertController.execute(fromElliotAll, showEntryBackground);
        if (showEntryBackground && fromElliotAll != NULL && fromElliotAll.elliotCurrent != NULL) {
            this.chartController.updateEntryBackground(fromElliotAll.elliotCurrent.currentOhlcBarTime, background);
        }
    }

    /**
     * 保存観測の更新後に旧世代のアラートとパネルを回収する。
     * @param fromViewChanged 表示範囲変更時は通常更新の保留中でも最新範囲を反映する。
     */
    void updateSavedDisplays(const bool fromViewChanged = false) {
        this.updateM5ObservationDisplay(fromViewChanged);
        this.prepareDatabaseAlertDisplay();
        this.eventTiming.markTimer(timerSavedDisplay);
    }

    /**
     * M5保存情報の取得・整形・描画全体を、更新省略と失敗も含めて計測する。
     */
    void updateM5ObservationDisplay(bool fromViewChanged = false) {
        if (this.m5ObservationDisplayController == NULL
                || (!fromViewChanged && this.chartRedrawSchedule.isPending())) {
            return;
        }

        ulong startMicroseconds = this.startSlowOperation();
        this.m5ObservationDisplayController.update(fromViewChanged);
        string timing = this.m5ObservationDisplayController.completeUpdateTiming(GetMicrosecondCount(), GetTickCount64());
        this.completeSlowOperation(stageM5ObservationUpdate, startMicroseconds);
        if (timing != "") {
            ulong logStartMicroseconds = this.startSlowOperation();
            this.logger.info(__FUNCTION__, timing);
            this.completeSlowOperation(stageLogOutput, logStartMicroseconds);
        }
    }

    /**
     * 連続する表示範囲の変更を集約し、タイマーが使えない場合は即時に処理する。
     */
    void requestChartChange() {
        if (this.chartChangeBatchingEnabled) {
            this.chartRedrawSchedule.request(GetTickCount64());

            return;
        }

        this.processChartChange();
    }

    /**
     * 順位帯と保存観測のホバーだけを更新し、保存パネルの待機期限は延長しない。
     */
    void processMouseMove(const int fromMouseX, const int fromMouseY) {
        this.rankDeltaBand.onMouseMove(fromMouseX, fromMouseY);
        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.onMouseMove(fromMouseX, fromMouseY);
        }
    }

    /**
     * パネルと保存マーカーで処理されなかったクリックだけを通常ボタンへ渡す。
     */
    void processObjectClick(const string fromObjectName) {
        if (ZigZagElliotPanelInteraction::onObjectClick(fromObjectName, this.elliotPanel,
                this.databaseAlertDisplayController, this.m5ObservationDisplayController, this.chartController)) {
            this.recordSavedPanelInteraction();

            return;
        }

        this.prepareDatabaseAlertDisplay();
        if (this.chartController == NULL || this.analysisController == NULL) {
            return;
        }

        ElliotAll *elliotAll = this.analysisController.getElliotAll();
        ulong startMicroseconds = this.chartController.startSlowOperation();
        if (this.chartController.onObjectClick(fromObjectName, elliotAll)) {
            this.completeRedraw();
        }

        this.chartController.completeSlowOperation(stageChartEvent, startMicroseconds);
    }

    /**
     * 最新の表示範囲で保存表示・順位帯・通貨強弱・波動をまとめて更新する。
     * テスターとタイマー代替時は画面変更イベントから即時実行する。
     * @return 波動の再描画を同じタイマーの分析に任せた場合true。
     */
    bool processChartChange(const bool fromDeferWaves = false) {
        this.updateSavedDisplays(true);
        if (this.chartController == NULL || this.analysisController == NULL) {
            return false;
        }

        ulong startMicroseconds = this.chartController.startSlowOperation();
        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);
        this.rankDeltaBand.draw(this.chartRedrawSchedule.isPending());
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.reposition();
        }

        bool needsRedraw = this.chartController.onChartChange(this.analysisController.getElliotAll(), fromDeferWaves);
        bool restoreLayers = needsRedraw || this.databaseAlertDisplayController != NULL || this.elliotPanel != NULL;
        if (restoreLayers) {
            this.redrawFixedLayers();
        }

        strengthBatch.finish(restoreLayers);
        this.chartController.completeSlowOperation(stageChartEvent, startMicroseconds);

        return fromDeferWaves && needsRedraw;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONTROLLER_MQH
