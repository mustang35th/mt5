//+------------------------------------------------------------------+
//|                                   ZigZagElliotChartLifecycle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_CHART_LIFECYCLE_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_CHART_LIFECYCLE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>
#include <Mstng\Draw\Info\DrawLabelCheckSchedule.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\JapanTimeAxisView.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisExecutor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotPanelAutoReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotTimerManager.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfigValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotControllerFactory.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常チャートの設定確認、制御クラスの生成・接続・解放と再初期化を担当する。
 */
class ZigZagElliotChartLifecycle : public ElliotAnalysisExecutor {
protected:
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
     * 初回の解放処理を安全に呼び出せるように参照と分析状態を初期化する。
     */
    void initializeDefaults() {
        this.currencyStrengthController = NULL;
        this.elliotPanel = NULL;
        this.savedObjectCleanup.reset();
        this.restoreDeleteEvents = false;
        this.analysisController = NULL;
        this.chartController = NULL;
        this.alertController = NULL;
        this.timerMode = true;
        this.resetRuntimeState(ZZE_DEFAULT_ANALYSIS_SECONDS);
        this.historyReadiness.reset();
    }

    /**
     * 設定を受け取った後に実行モード、テスター進捗、分析間隔とログを初期化する。
     */
    void initializeRuntime() {
        this.timerMode = !Util::isStrategyTester();
        this.testerProgress.reset(!this.timerMode, GetTickCount64(),
            this.config.mtf3In3AlertTesterSaveStartTime, this.config.mtf3In3AlertDatabaseEnabled);
        this.resetRuntimeState(ZZE_DEFAULT_ANALYSIS_SECONDS);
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
        if (ZigZagElliotConfig::supportsDatabaseAlertDisplay(this.marketContext.timeFrame)) {
            this.elliotPanel.enableAlertFilter(this.config.databaseAlertDisplayEntryOnly,
                this.savedDisplays.hasAlerts(), this.marketContext.timeFrame == PERIOD_M1);
        }

        this.elliotPanel.setDistributedChecks(this.timerMode);
        this.subscribeDeleteEvents();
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
     * 生成・初期化・終了時に共通する診断と判定の実行状態を初期化する。
     * 生成・初期化時は既定の間隔、終了時は適用中の間隔で予約を解除する。
     * 履歴準備のリセットは生成・終了時だけ呼び出し元で行う。
     */
    void resetRuntimeState(const int fromIntervalSeconds) {
        this.analysisSchedule.reset(fromIntervalSeconds);
        this.updateTimingStats.reset();
        this.timingDiagnostics.reset();
        this.eventTiming.reset();
        this.normalTimerEvent = false;
        this.analysisState.reset();
        this.idleAnalysis.reset();
    }

    /**
     * タイマー停止後、保存表示から先に解放して参照先の寿命を守る。
     */
    void releaseControllers() {
        this.unsubscribeDeleteEvents();
        this.rankDeltaBand.destroy();
        this.savedDisplays.release();
        this.releaseChartCorrection(false);
        ZigZagElliotControllerFactory::releaseAlertAndChart(this.alertController, this.chartController, this.elliotPanel);
        ZigZagElliotControllerFactory::releaseStrengthAndAnalysis(this.currencyStrengthController, this.analysisController);
    }

private:
    /** 自分で削除通知を有効にしたチャートだけ終了時に戻す。 */
    bool restoreDeleteEvents;

    /**
     * 通常チャートで削除通知を購読する。既に有効な設定は借用する。
     */
    void subscribeDeleteEvents() {
        long subscribed = 0;
        if (this.timerMode && ChartGetInteger(0, CHART_EVENT_OBJECT_DELETE, 0, subscribed) && subscribed == 0) {
            this.restoreDeleteEvents = ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
        }

        this.applyDeleteEvents(this.timerMode && (subscribed != 0 || this.restoreDeleteEvents));
    }

    /**
     * 巡回処理を通常周期へ戻し、自分で有効にした通知だけを解除する。
     */
    void unsubscribeDeleteEvents() {
        this.applyDeleteEvents(false);
        if (this.restoreDeleteEvents) {
            ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, false);
            this.restoreDeleteEvents = false;
        }
    }

    /**
     * ラベル・保存観測の状態欄・波動の巡回処理へ同じ購読状態を渡す。
     */
    void applyDeleteEvents(const bool fromEnabled) {
        DrawLabelCheckSchedule::setDeleteEvents(fromEnabled);
        DrawObjectAuditSchedule::setDeleteEvents(fromEnabled);
        DrawObjectCheckSchedule::setDeleteEvents(fromEnabled);
        JapanTimeAxisView::setDeleteEvents(fromEnabled);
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
                this.analysisState.gapRequirements, this.currencyStrengthController)
            && this.rankDeltaBand.initialize(this.marketContext.symbolName, this.config, this.timerMode)
            && this.analysisController.initializeOutput();
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_CHART_LIFECYCLE_MQH
