//+------------------------------------------------------------------+
//|                              ZigZagElliotMonitorChartManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_MANAGER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_MANAGER_MQH

#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotChartSettings.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Chart\ZigZagElliotMonitorChartRegistry.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Chart\ZigZagElliotMonitorChartStatus.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorTypes.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 監視足の成立結果と手動操作のチャート表示、および自動表示の重複起動を管理する。
 * 自分が開いたチャートだけを上限に数え、終了時もチャートは閉じない。
 */
class ZigZagElliotMonitorChartManager {
public:
    /**
     * チャート操作前の状態を準備する。
     */
    ZigZagElliotMonitorChartManager() {
        this.initialized = false;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * チャートを残したまま管理情報を解放する。
     */
    ~ZigZagElliotMonitorChartManager() {
        this.destroy();
    }

    /**
     * 監視元を保護するためのIDと、表示条件を保持する。
     *
     * @return 通常チャートで初期化できた場合true。
     */
    bool initialize(long fromMonitorChartId, ZigZagElliotMonitorConfig &fromConfig) {
        this.destroy();

        if (Util::isStrategyTester() || fromMonitorChartId <= 0 || fromConfig.maxOpenCharts <= 0) {
            return false;
        }

        this.registry.reset(fromMonitorChartId);
        this.config = fromConfig;
        long chartIds[];
        if (!this.registry.loadChartIds(chartIds)) {
            this.logger.error(__FUNCTION__, "監視元チャートを確認できません。" + this.registry.getError());
            this.registry.reset(0);
            return false;
        }

        this.initialized = true;

        return true;
    }

    /**
     * 成立結果を稼働中に一度だけ処理し、チャート表示の状態を返す。
     * 上限や失敗も処理済みとし、手動で閉じた同じシグナルを再起動しない。
     */
    ENUM_ZIGZAG_MONITOR_CHART_STATUS openEntry(const string fromSymbolName, const ZigZagElliotMonitorResult &fromResult) {
        if (Util::isStrategyTester()) {
            return ZIGZAG_MONITOR_CHART_TESTER;
        }

        if (!this.initialized) {
            return ZIGZAG_MONITOR_CHART_NOT_READY;
        }

        if (fromResult.status != ZIGZAG_MONITOR_ENTRY) {
            return ZIGZAG_MONITOR_CHART_NOT_ENTRY;
        }

        if (fromSymbolName == "" || fromResult.signalTime <= 0) {
            return ZIGZAG_MONITOR_CHART_INVALID;
        }

        string direction = "SELL";
        if (fromResult.isBuy) {
            direction = "BUY";
        }

        string signalKey = fromSymbolName + "|" + MonitorFrame::label() + "|" + IntegerToString((long)fromResult.signalTime) + "|" + direction;
        if (this.isSignalProcessed(signalKey)) {
            return ZIGZAG_MONITOR_CHART_PROCESSED;
        }

        // 起動前に記録できなければ操作を止め、失敗の連打も防ぐ。
        if (!this.recordSignal(signalKey)) {
            this.initialized = false;
            this.logger.error(__FUNCTION__, "シグナルの管理領域を確保できません。チャート表示を停止します。");
            return ZIGZAG_MONITOR_CHART_MANAGEMENT_FAILED;
        }

        return this.openChart(fromSymbolName, false);
    }

    /**
     * 成立条件や自動表示設定に関係なく、指定通貨の監視足を手動で前面表示する。
     * 自動表示の処理済みシグナルには触れず、閉じたチャートも再表示できる。
     */
    ENUM_ZIGZAG_MONITOR_CHART_STATUS openManual(const string fromSymbolName) {
        if (Util::isStrategyTester()) {
            return ZIGZAG_MONITOR_CHART_TESTER;
        }

        if (!this.initialized) {
            return ZIGZAG_MONITOR_CHART_NOT_READY;
        }

        if (fromSymbolName == "") {
            return ZIGZAG_MONITOR_CHART_INVALID;
        }

        return this.openChart(fromSymbolName, true);
    }

    /**
     * 1回の巡回中だけ、正常取得したチャート一覧を共有する。
     */
    void beginChartListSharing() {
        this.registry.beginChartListSharing();
    }

    /**
     * 巡回外の手動操作や次の巡回へ一覧を持ち越さない。
     */
    void endChartListSharing() {
        this.registry.endChartListSharing();
    }

    /**
     * 閉じられたチャートを除き、この管理機能が開いたチャート数を返す。
     *
     * @return 管理中の件数。参照できない場合は0件と区別して-1。
     */
    int getOpenCount() {
        if (!this.initialized || Util::isStrategyTester()) {
            return -1;
        }

        long chartIds[];
        if (!this.registry.loadChartIds(chartIds)) {
            return -1;
        }

        this.registry.removeClosedCharts(chartIds);

        return this.registry.count();
    }

    /**
     * 管理配列だけを解放し、既存チャートも作成したチャートも変更しない。
     */
    void destroy() {
        this.registry.reset(0);
        ArrayFree(this.processedSignalKeys);
        this.initialized = false;
    }

private:
    /** 監視元の保護、管理中のIDと巡回内の一覧。 */
    ZigZagElliotMonitorChartRegistry registry;

    /** 初期化に成功した場合true。 */
    bool initialized;

    /** 起動上限・テンプレート・前面表示の設定。 */
    ZigZagElliotMonitorConfig config;

    /** この稼働中に処理したシグナル。失敗と上限も含む。 */
    string processedSignalKeys[];

    /** チャート操作のログ。 */
    Logger logger;

    /**
     * 既存チャートの再利用と新規作成を共通化し、自動・手動で同じ上限を守る。
     *
     * @param fromSymbolName 対象の実銘柄名。
     * @param fromManual 手動表示の場合true。自動表示のみ参照設定を渡す。
     * @return チャート表示の状態。
     */
    ENUM_ZIGZAG_MONITOR_CHART_STATUS openChart(const string fromSymbolName, const bool fromManual) {
        long chartIds[];
        if (!this.registry.loadChartIds(chartIds)) {
            this.logger.error(__FUNCTION__, "チャート一覧の参照に失敗しました。symbol=" + fromSymbolName
                + " " + this.registry.getError());
            return ZIGZAG_MONITOR_CHART_LOOKUP_FAILED;
        }

        this.registry.removeClosedCharts(chartIds);
        long existingChartId = 0;
        if (!this.registry.findExistingChart(chartIds, fromSymbolName, existingChartId)) {
            this.registry.invalidateChartList();
            this.logger.error(__FUNCTION__, "既存チャートの参照に失敗しました。symbol=" + fromSymbolName);
            return ZIGZAG_MONITOR_CHART_LOOKUP_FAILED;
        }

        if (existingChartId > 0) {
            this.bringToFront(existingChartId, fromManual);
            return ZIGZAG_MONITOR_CHART_EXISTING;
        }

        int openCount = this.registry.count();
        if (openCount >= this.config.maxOpenCharts) {
            return ZIGZAG_MONITOR_CHART_LIMIT;
        }

        // 起動に成功した後で管理領域が不足しないよう、先に1件分を確保する。
        if (!this.registry.reserveOpen()) {
            this.logger.error(__FUNCTION__, "チャートの管理領域を確保できません。symbol=" + fromSymbolName);
            return ZIGZAG_MONITOR_CHART_MANAGEMENT_FAILED;
        }

        ResetLastError();
        long chartId = ChartOpen(fromSymbolName, _Period);
        int errorCode = GetLastError();
        if (!this.registry.finishOpen(chartId)) {
            this.logger.error(__FUNCTION__, "ChartOpen失敗。symbol=" + fromSymbolName + " error=" + IntegerToString(errorCode));
            return ZIGZAG_MONITOR_CHART_OPEN_FAILED;
        }

        ENUM_ZIGZAG_MONITOR_CHART_STATUS displayStatus = ZIGZAG_MONITOR_CHART_OPENED;
        if (this.config.templateName != "") {
            string reservation = "";
            if (!fromManual) {
                reservation = ZigZagElliotChartSettings::publish(chartId, fromSymbolName, _Period, this.config.entryConfig);
                if (reservation == "") {
                    this.logger.error(__FUNCTION__, "通貨強弱DB設定の引継ぎ予約に失敗。symbol=" + fromSymbolName);
                }
            }

            ResetLastError();
            if (ChartApplyTemplate(chartId, this.config.templateName)) {
                // trueはチャートキューへの受付であり、適用完了の確認ではない。
                displayStatus = ZIGZAG_MONITOR_CHART_TEMPLATE_ACCEPTED;
            } else {
                errorCode = GetLastError();
                if (reservation != "") {
                    GlobalVariableDel(reservation);
                }

                this.logger.error(__FUNCTION__, "ChartApplyTemplate失敗。symbol=" + fromSymbolName + " error=" + IntegerToString(errorCode));
                displayStatus = ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED;
            }
        }

        this.bringToFront(chartId, fromManual);
        this.logger.info(__FUNCTION__, "チャート表示。symbol=" + fromSymbolName + " chartId=" + IntegerToString(chartId) + " status=" + ZigZagElliotMonitorChartStatus::label(displayStatus));

        return displayStatus;
    }

    /**
     * 同じ実銘柄・監視足・基準時刻・方向を既に処理したか確認する。
     */
    bool isSignalProcessed(const string fromSignalKey) {
        for (int i = ArraySize(this.processedSignalKeys) - 1; i >= 0; i--) {
            if (this.processedSignalKeys[i] == fromSignalKey) {
                return true;
            }
        }

        return false;
    }

    /**
     * 失敗や手動クローズの後も再起動しないため、処理前にキーを記録する。
     */
    bool recordSignal(const string fromSignalKey) {
        int count = ArraySize(this.processedSignalKeys);
        if (ArrayResize(this.processedSignalKeys, count + 1, 128) != count + 1) {
            return false;
        }

        this.processedSignalKeys[count] = fromSignalKey;

        return true;
    }

    /**
     * 手動操作時、または設定されている場合に対象チャートの前面表示を要求する。
     */
    void bringToFront(const long fromChartId, const bool fromForce) {
        if ((!fromForce && !this.config.bringToFront) || fromChartId <= 0 || this.registry.isProtectedChart(fromChartId)) {
            return;
        }

        ResetLastError();
        if (!ChartSetInteger(fromChartId, CHART_BRING_TO_TOP, true)) {
            this.logger.error(__FUNCTION__, "チャートの前面表示に失敗しました。chartId=" + IntegerToString(fromChartId) + " error=" + IntegerToString(GetLastError()));
            return;
        }

        if (fromForce) {
            ChartRedraw(fromChartId);
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_MANAGER_MQH
