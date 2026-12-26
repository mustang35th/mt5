//+------------------------------------------------------------------+
//|                                    ZigZagElliotSavedDisplays.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_SAVED_DISPLAYS_MQH
#define MSTNG_ZIGZAG_ELLIOT_SAVED_DISPLAYS_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotLayerController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotPanelAutoReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotPanelInteraction.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetailScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版の保存アラートと保存M5観測の表示を所有する。
 * 共有パネルは呼出元が所有し、パネル破棄前に両方の保存表示を解放する。
 */
class ZigZagElliotSavedDisplays {
public:
    /**
     * 保存表示を作成していない状態で開始する。
     */
    ZigZagElliotSavedDisplays() {
        this.databaseAlertDisplayController = NULL;
        this.m5ObservationDisplayController = NULL;
        this.batchMarkers = false;
        this.markerRestorePending = false;
    }

    /**
     * 初期化を途中で終了した場合も残っている表示を解放する。
     */
    ~ZigZagElliotSavedDisplays() {
        this.release();
    }

    /**
     * 対象の表示を順に準備し、失敗時は作成済みの表示も含めて解放する。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig, Logger &fromLogger) {
        this.release();
        if (!this.initializeDatabaseAlertDisplay(fromMarketContext, fromConfig)
                || !this.initializeObservationDisplay(fromMarketContext, fromConfig, fromLogger)) {
            this.release();

            return false;
        }

        return true;
    }

    /**
     * 作成済みの表示だけに同じパネルを接続する。
     */
    void connectPanel(DrawElliotPanel *fromPanel) {
        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.setPanel(fromPanel);
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.setPanel(fromPanel);
        }
    }

    /**
     * 保存アラートの表示を返す。対象外の場合はNULL。
     */
    DatabaseAlertDisplayController *getAlerts() {
        return this.databaseAlertDisplayController;
    }

    /**
     * 保存M5観測の表示を返す。対象外の場合はNULL。
     */
    M5ObservationDisplayController *getObservations() {
        return this.m5ObservationDisplayController;
    }

    /**
     * 保存アラートの更新を計測する必要があるか返す。
     */
    bool hasAlerts() const {
        return this.databaseAlertDisplayController != NULL;
    }

    /**
     * 次の通常更新にまとめられる保存アラートの読込予約がある場合true。
     */
    bool hasPendingAlerts() {
        return this.hasAlerts() && this.databaseAlertDisplayController.hasPendingUpdate();
    }

    /**
     * 管理中の保存マーカーが削除された場合、次の観測更新でまとめて復旧する。
     */
    void noticeMarkerDeletion(const string fromName) {
        if (this.hasObservations() && this.m5ObservationDisplayController.noticeMarkerDeletion(fromName)) {
            this.markerRestorePending = true;
        }
    }

    /**
     * 保存M5観測の更新を計測する必要があるか返す。
     */
    bool hasObservations() const {
        return this.m5ObservationDisplayController != NULL;
    }

    /**
     * 画面操作や通常の保存表示更新がないタイマーで座標変換を進められるか返す。
     */
    bool hasMarkerSlice() {
        return this.hasObservations() && this.m5ObservationDisplayController.hasMarkerSlice();
    }

    /**
     * 通常更新の読込予定と復旧要求を変更せずに、保持中の観測を配置する。
     */
    void resumeMarkerSlice() {
        if (this.hasMarkerSlice()) {
            DrawSyncScope syncScope(syncMarkers);
            this.m5ObservationDisplayController.redraw(true);
        }
    }

    /**
     * 分析後の通常チャートでは読込だけを予約し、テスターと予約消化時は即時更新する。
     */
    void updateAlerts(const datetime fromBarTime, ElliotChartController *fromChart = NULL,
            const bool fromDefer = false) {
        if (!this.hasAlerts()) {
            return;
        }

        datetime knownTime = TimeCurrent();
        string server = AccountInfoString(ACCOUNT_SERVER);
        if (fromDefer && this.databaseAlertDisplayController.deferUpdate(fromBarTime, knownTime, server)) {
            return;
        }

        AlertDisplayTiming *timing = NULL;
        if (fromChart != NULL) {
            timing = fromChart.beginAlertDisplayTiming();
        }

        DrawSyncScope syncScope(syncAlerts);
        this.databaseAlertDisplayController.update(fromBarTime, knownTime, server, timing);
        if (this.databaseAlertDisplayController.hasCreatedMarkers()) {
            DrawLayerOrder::invalidate(frontAlert);
        }

        if (fromChart != NULL) {
            fromChart.completeAlertDisplayTiming(timing);
        }
    }

    /**
     * 予約した足を現在の接続先・既知時刻で読み直し、保存マーカーとパネルの重なり順を戻す。
     */
    bool flushAlerts(const ulong fromNow, const bool fromBusy, ElliotChartController *fromChart,
            CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel) {
        if (!this.hasAlerts()) {
            return false;
        }

        datetime bar = this.databaseAlertDisplayController.takePendingBar(fromNow, fromBusy);
        if (bar == 0) {
            return false;
        }

        ZigZagElliotStrengthBatch strengthBatch(fromStrength, fromChart);
        this.updateAlerts(bar, fromChart);
        if (this.databaseAlertDisplayController.hasCreatedMarkers()) {
            this.restoreAnalysisLayers(fromStrength, fromPanel);
        }
        strengthBatch.finish(true);

        return true;
    }

    /**
     * スクロール中の通常更新を保留し、確定した表示範囲で観測を更新する。
     * チャートの初期化前でも観測とログは処理し、時間計測だけを省く。
     */
    void refreshObservations(const bool fromViewChanged, ElliotChartRedrawSchedule &fromSchedule,
            ElliotChartController *fromChart, Logger &fromLogger, const string fromMethod) {
        if (!this.hasObservations() || (!fromViewChanged && fromSchedule.isPending())) {
            return;
        }

        ulong started = 0;
        if (fromChart != NULL) {
            started = fromChart.startSlowOperation();
        }

        string timing = this.updateObservations(fromViewChanged);
        if (fromChart != NULL) {
            fromChart.completeSlowOperation(stageM5ObservationUpdate, started);
        }

        if (timing == "") {
            return;
        }

        if (fromChart != NULL) {
            started = fromChart.startSlowOperation();
        }

        fromLogger.info(fromMethod, timing);
        if (fromChart != NULL) {
            fromChart.completeSlowOperation(stageLogOutput, started);
        }
    }

    /**
     * 保存M5観測の更新と区間計測の終了を対にし、出力対象の診断文を返す。
     */
    string updateObservations(const bool fromViewChanged) {
        DrawSyncScope syncScope(syncMarkers);
        if (!this.hasObservations()) {
            return "";
        }

        {
            ElliotUpdateDetailScope timing(detailMarkerRestore, this.markerRestorePending);
            this.m5ObservationDisplayController.update(fromViewChanged, this.markerRestorePending);
        }

        this.markerRestorePending = false;

        return this.m5ObservationDisplayController.completeUpdateTiming(GetMicrosecondCount(), GetTickCount64());
    }

    /**
     * 優先分析中のマーカー再描画を、後続の保存観測更新にまとめる。
     */
    void batchMarkerRestore(const bool fromEnabled) {
        this.batchMarkers = fromEnabled;
    }

    /**
     * 分析後は通貨強弱、保存マーカー、パネルの順で表示を戻す。
     */
    void restoreAnalysisLayers(CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel) {
        // 既に予約済みの復元は、一括更新が完了するまで維持する。
        if (ZigZagElliotLayerController::restoreAfterAnalysis(fromStrength,
                this.m5ObservationDisplayController, fromPanel, this.batchMarkers)) {
            this.markerRestorePending = true;
        }
    }

    /**
     * 画面操作後は更新済みの保存マーカーを再描画せず、DBアラートと固定表示を戻す。
     */
    bool restoreFixedLayers(const bool fromNeedsRedraw, CurrencyStrengthPairRankController *fromStrength,
            DrawElliotPanel *fromPanel) {
        bool keptView = !fromNeedsRedraw && (this.m5ObservationDisplayController == NULL
            || this.m5ObservationDisplayController.keptChartView());

        return ZigZagElliotLayerController::restoreAfterChartChange(fromNeedsRedraw,
            this.databaseAlertDisplayController, fromStrength, fromPanel, keptView);
    }

    /**
     * 保存観測のホバーだけを更新する。操作の待機期限には影響しない。
     */
    void onMouseMove(const int fromMouseX, const int fromMouseY) {
        if (this.hasObservations()) {
            this.m5ObservationDisplayController.onMouseMove(fromMouseX, fromMouseY);
        }
    }

    /**
     * 保存観測の選択に成功したときだけパネルとチャートの表示状態を同期する。
     */
    bool handleBarClick(const int fromX, const int fromY, ElliotChartController *fromChart) {
        if (!this.hasObservations() || !this.m5ObservationDisplayController.onBarClick(fromX, fromY)) {
            return false;
        }

        if (fromChart != NULL) {
            fromChart.syncElliotPanelState();
        }

        DrawChartRedrawBatch::request(0);

        return true;
    }

    /**
     * パネル、アラート、観測マーカーの順にクリックを照合する。
     */
    bool handlePanelClick(const string fromObjectName, DrawElliotPanel *fromPanel, ElliotChartController *fromChart) {
        bool handled = ZigZagElliotPanelInteraction::onObjectClick(fromObjectName, fromPanel,
            this.databaseAlertDisplayController, this.m5ObservationDisplayController, fromChart);
        if (handled && this.hasObservations() && fromPanel != NULL && fromPanel.isSavedAlertMode()) {
            this.m5ObservationDisplayController.syncSelectionLine();
        }

        return handled;
    }

    /**
     * 現在表示への自動復帰時に、接続中の保存観測を使って表示を同期する。
     */
    void restoreLiveIfDue(ZigZagElliotPanelAutoReturn &fromIdle, DrawElliotPanel *fromPanel,
            const int fromSeconds, ElliotChartController *fromChart) {
        fromIdle.restoreIfDue(fromPanel, fromSeconds, this.m5ObservationDisplayController, fromChart);
    }

    /**
     * 有効な表示の所有プレフィックスを保護して旧世代のアラート・パネル・保存観測を回収する。
     */
    void cleanupIfPending(ZigZagElliotObjectCleanup &fromCleanup, DrawElliotPanel *fromPanel) {
        if (!fromCleanup.isPending()) {
            return;
        }

        string keepPrefix = "";
        if (this.databaseAlertDisplayController != NULL) {
            keepPrefix = this.databaseAlertDisplayController.getObjectPrefix();
        }

        string panelPrefix = "";
        if (fromPanel != NULL) {
            panelPrefix = fromPanel.getOwnerPrefix();
        }

        string observationPrefix = "";
        if (this.m5ObservationDisplayController != NULL) {
            observationPrefix = this.m5ObservationDisplayController.getObjectPrefix();
        }

        fromCleanup.collect(keepPrefix, panelPrefix, observationPrefix);
    }

    /**
     * 共有パネルを参照する保存M5観測とDBアラートの表示を先に解放する。
     */
    void release() {
        this.batchMarkers = false;
        this.markerRestorePending = false;
        if (this.m5ObservationDisplayController != NULL) {
            delete this.m5ObservationDisplayController;
            this.m5ObservationDisplayController = NULL;
        }

        if (this.databaseAlertDisplayController != NULL) {
            delete this.databaseAlertDisplayController;
            this.databaseAlertDisplayController = NULL;
        }
    }

private:
    /** 優先分析中のマーカー再描画を保存観測更新にまとめる場合true。 */
    bool batchMarkers;

    /** 通常更新の保留やスクロールを経ても復元が必要な場合true。 */
    bool markerRestorePending;

    /** 通常版M1・M5・M15・H1の保存済みアラート表示。有効時だけ保持する。 */
    DatabaseAlertDisplayController *databaseAlertDisplayController;

    /** 通常版M1・M5・M15・H1・H4・D1の保存済みM5観測表示。有効時だけ保持する。 */
    M5ObservationDisplayController *m5ObservationDisplayController;

    /**
     * 対象時間足で保存アラートの表示が有効な場合だけ初期化する。
     */
    bool initializeDatabaseAlertDisplay(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if (fromConfig.databaseAlertDisplayEnabled
                && ZigZagElliotConfig::supportsDatabaseAlertDisplay(fromMarketContext.timeFrame)) {
            this.databaseAlertDisplayController = new DatabaseAlertDisplayController();
            if (this.databaseAlertDisplayController == NULL
                    || !this.databaseAlertDisplayController.initialize(fromMarketContext, fromConfig)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 対象時間足で保存M5観測の表示が有効な場合だけ初期化する。
     */
    bool initializeObservationDisplay(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig, Logger &fromLogger) {
        if (fromConfig.m5ObservationDisplayEnabled
                && ZigZagElliotConfig::supportsM5ObservationDisplay(fromMarketContext.timeFrame)) {
            this.m5ObservationDisplayController = new M5ObservationDisplayController();
            if (this.m5ObservationDisplayController == NULL
                    || !this.m5ObservationDisplayController.initialize(fromMarketContext, fromConfig)) {
                fromLogger.error("ZigZagElliotController::initializeObservationDisplay", "M5 observation display settings are invalid");
                return false;
            }
        }

        return true;
    }
};

#endif
