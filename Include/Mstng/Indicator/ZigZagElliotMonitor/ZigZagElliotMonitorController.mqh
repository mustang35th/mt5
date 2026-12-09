#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_CONTROLLER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_CONTROLLER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Draw\DrawZigZagElliotMonitor.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorChartManager.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorEvaluationObserver.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorEvaluator.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorNotification.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorScanCycle.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorSelection.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorTarget.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorTargetRegistry.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\PriceHistorySymbolResolver.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨ペアを1件ずつ監視し、同じM1枠の全件完了後に優先ENTRYを1件表示する。
 */
class ZigZagElliotMonitorController : public ZigZagElliotMonitorEvaluationObserver {
public:
    /**
     * 所有資源を初期化する。
     */
    ZigZagElliotMonitorController() {
        this.chartId = 0;
        this.scanCycle.reset();
        this.lastEvaluationTime = 0;
        this.lastOpenCount = -2;
        this.monitoring = false;
        this.autoOpen = false;
        this.initialized = false;
        this.executing = false;
        this.chartChangeBatchingEnabled = false;
        this.selectedStates = NULL;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 所有資源と自分の描画を解放する。
     */
    ~ZigZagElliotMonitorController() {
        this.destroy();
    }

    /**
     * 対象通貨・判定器・チャート管理・一覧を準備する。
     */
    bool initialize(const long fromChartId, ZigZagElliotMonitorConfig &fromConfig) {
        this.destroy();
        if (Util::isStrategyTester() || fromChartId <= 0
                || !ZigZagElliotMonitorTarget::isValid(fromConfig.targetMode)) {
            return false;
        }

        this.chartId = fromChartId;
        this.config = fromConfig;
        this.monitoring = this.config.monitoringEnabled;
        this.autoOpen = this.config.autoOpenEnabled;
        this.prefix = "ZzeMon" + (string)this.chartId + "-" + (string)GetTickCount() + "-";
        if (!this.buildTargets() || !this.evaluator.initialize(this.config)
                || !this.chartManager.initialize(this.chartId, this.config)
                || !this.view.initialize(this.chartId, this.prefix, this.config.fontSize,
                    this.config.terminalDisplayName)) {
            this.destroy();

            return false;
        }

        this.initialized = true;
        this.updateView();

        return true;
    }

    /**
     * 描画用の100msタイマーを開始し、利用できない場合は従来の1秒タイマーへ戻す。
     */
    bool startTimer() {
        if (!this.initialized) {
            return false;
        }

        this.chartRedrawSchedule.reset(GetTickCount64());
        this.chartChangeBatchingEnabled = EventSetMillisecondTimer(100);
        if (this.chartChangeBatchingEnabled) {
            return true;
        }

        return EventSetTimer(1);
    }

    /**
     * 画面変更をまとめて反映し、監視巡回は1秒区間ごとに最大1回実行する。
     */
    void onTimer() {
        if (!this.initialized || this.executing) {
            return;
        }

        if (!this.chartChangeBatchingEnabled) {
            this.processNext();

            return;
        }

        ulong now = GetTickCount64();
        bool chartChangeDue = this.chartRedrawSchedule.takeChartChange(now);
        bool monitorDue = this.chartRedrawSchedule.takeTimerUpdate(now);
        if (chartChangeDue) {
            this.updateView(false);
        }

        if (monitorDue) {
            this.processNext();
        }
    }

    /**
     * 150msを目安に軽い判定を巡回し、波動分析は1巡回につき最大1通貨にする。
     * 実行中の評価は中断せず、処理した次の通貨から次回を再開する。
     */
    void processNext() {
        if (!this.initialized || this.executing || this.selectedStates == NULL) {
            return;
        }

        this.executing = true;
        this.chartManager.beginChartListSharing();
        ulong startedTick = GetTickCount64();
        bool changed = this.progress.targetBarTime != ZigZagElliotMonitorProgress::getCurrentBarTime();
        int total = this.selectedStates.Total();
        if (this.monitoring && total > 0) {
            this.selection.begin(ZigZagElliotMonitorProgress::getCurrentBarTime(), *this.selectedStates);
            this.scanCycle.begin(total, startedTick);
            while (true) {
                if (this.selection.barTime != ZigZagElliotMonitorProgress::getCurrentBarTime()) {
                    break;
                }

                int index = this.scanCycle.takeNext();
                if (index < 0) {
                    break;
                }

                ZigZagElliotMonitorSymbolState *state = this.selectedStates.At(index);
                if (state == NULL) {
                    continue;
                }

                if (state.symbolName == "" && state.evaluationState.isRetryDue(GetTickCount64())) {
                    string resolvedSymbol = PriceHistorySymbolResolver::resolve(state.canonicalSymbolName);
                    if (resolvedSymbol != "") {
                        state.symbolName = resolvedSymbol;
                        state.marketContext.setSymbolName(resolvedSymbol);
                    }
                }

                ZigZagElliotMonitorResult result;
                result.reset();
                if (!this.evaluator.evaluate(*state, result, GetPointer(this))) {
                    continue;
                }

                this.progress.activeSymbol = "";
                this.progress.lastSymbol = state.canonicalSymbolName;
                this.progress.lastDurationMs = result.durationMs;
                state.result = result;
                state.displayDirty = true;
                this.lastEvaluationTime = result.evaluatedAtSrv;
                if (result.completed) {
                    state.baselineReady = true;
                }

                if (result.status == ZIGZAG_MONITOR_ENTRY) {
                    state.lastEntryTime = result.evaluatedAtSrv;
                    state.lastEntryIsBuy = result.isBuy;

                    // ENTRY通知は従来どおり行い、チャート選定は全件完了まで保留する。
                    this.updateView(false, false);
                    bool isGmo = this.targetRegistry.isSelected(state.canonicalSymbolName, ZIGZAG_MONITOR_TARGET_GMO);
                    ZigZagElliotMonitorNotification::notify(this.config.entryNotificationMode,
                        state.canonicalSymbolName, isGmo, result);

                    if (!this.autoOpen) {
                        state.chartStatus = "自動表示OFF";
                    } else {
                        state.chartStatus = "選定待ち";
                    }

                    state.displayDirty = true;
                }

                changed = true;
                this.scanCycle.finishEvaluation(result.analysisAttempted);
            }

            string selectionMessage = this.selection.message;
            int selectedIndex = this.selection.select(*this.selectedStates, this.evaluator, this.autoOpen);
            if (selectedIndex >= 0) {
                ZigZagElliotMonitorSymbolState *selected = this.selectedStates.At(selectedIndex);
                // 比較後に足や気配が変わっていないか、起動直前にも確認する。
                if (this.evaluator.prepareAutoDisplay(*selected, this.selection.barTime)) {
                    string status = this.chartManager.openEntry(selected.symbolName, selected.result);
                    selected.chartStatus = "優先 " + status;
                    this.selection.recordDisplay(selected.canonicalSymbolName, status);
                    this.selection.message += " ・ " + status;
                } else {
                    selected.chartStatus = "起動直前の再確認で見送り";
                    this.selection.message += " ・ 起動直前の再確認で見送り";
                }

                selected.displayDirty = true;
            }

            if (selectionMessage != this.selection.message) {
                changed = true;
                this.logger.info(__FUNCTION__, "M1表示選定 " + TimeToString(this.selection.barTime)
                    + " " + this.selection.message);
            }
        }

        int openCount = this.chartManager.getOpenCount();
        if (changed || openCount != this.lastOpenCount) {
            this.lastOpenCount = openCount;
            this.updateView(false, false);
        }

        this.chartManager.endChartListSharing();
        this.executing = false;
    }

    /**
     * スキップされなかった通貨だけを確認中として描画する。
     * 表示専用の時刻を記録し、判定足・シグナル回数には触れない。
     */
    virtual void onEvaluationStarted(ZigZagElliotMonitorSymbolState &fromState) {
        fromState.lastAttemptBarTime = ZigZagElliotMonitorProgress::getCurrentBarTime();
        fromState.displayDirty = true;
        this.progress.activeSymbol = fromState.canonicalSymbolName;
        this.updateView(false, false);
    }

    /**
     * 監視対象・監視・自動表示・表示順の切替、通貨別の手動表示、画面サイズ変更を処理する。
     * コンボボックスへ座標とコントロール通知を渡し、操作の背面への伝播を防ぐ。
     */
    void handleChartEvent(const int fromId, const string fromObjectName,
            const long fromLongParam = 0, const double fromDoubleParam = 0.0) {
        if (!this.initialized) {
            return;
        }

        bool sortChanged = false;
        bool targetChanged = false;
        ENUM_ZIGZAG_MONITOR_TARGET selectedTarget = this.config.targetMode;
        if (this.view.handleControlEvent(fromId, fromLongParam, fromDoubleParam,
                fromObjectName, sortChanged, targetChanged, selectedTarget)) {
            if (targetChanged && !this.applyTargetMode(selectedTarget)) {
                this.logger.error(__FUNCTION__, "監視対象の切替に失敗しました。現在の対象を維持します。");
            }

            if (sortChanged || targetChanged) {
                this.updateView(false);
            }

            return;
        }

        if (fromId == CHARTEVENT_CHART_CHANGE) {
            if (this.chartChangeBatchingEnabled) {
                this.chartRedrawSchedule.request(GetTickCount64());
            } else {
                this.updateView();
            }

            return;
        }

        if (fromId != CHARTEVENT_OBJECT_CLICK) {
            return;
        }

        if (fromObjectName == this.view.getMonitorButtonName()) {
            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            this.monitoring = !this.monitoring;
            if (this.monitoring) {
                this.resetBaselines();
            }

            this.updateView();
        } else if (fromObjectName == this.view.getAutoButtonName()) {
            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            this.autoOpen = !this.autoOpen;
            this.updateView();
        } else if (this.view.handleViewClick(fromObjectName) || this.view.handleSortClick(fromObjectName)) {
            this.updateView(false);
        } else {
            this.openManualChart(fromObjectName);
        }
    }

    /**
     * 開いたチャートは残し、自分が所有する資源だけを解放する。
     */
    void destroy() {
        this.initialized = false;
        this.chartChangeBatchingEnabled = false;
        this.chartRedrawSchedule.reset(0);
        this.view.destroy();
        this.chartManager.destroy();
        this.selectedStates = NULL;
        this.targetRegistry.destroy();
        this.evaluator.destroy();
        this.scanCycle.reset();
        this.lastEvaluationTime = 0;
        this.lastOpenCount = -2;
        this.executing = false;
        this.progress.reset();
        this.selection.reset();
        this.selection.displayedSymbol = "";
    }

private:
    /** 監視元チャート。 */
    long chartId;

    /** このインスタンスの描画名接頭辞。 */
    string prefix;

    /** 共通設定。 */
    ZigZagElliotMonitorConfig config;

    /** 全通貨の状態と選択中一覧を所有する監視対象管理。 */
    ZigZagElliotMonitorTargetRegistry targetRegistry;

    /** 対象管理から借用する選択中一覧。切替成功時に更新し、破棄前に解除する。 */
    CArrayObj *selectedStates;

    /** 既存M1判定を呼び出す担当。 */
    ZigZagElliotMonitorEvaluator evaluator;

    /** チャート起動と重複管理の担当。 */
    ZigZagElliotMonitorChartManager chartManager;

    /** 一覧描画の担当。 */
    DrawZigZagElliotMonitor view;

    /** 今回のM1足の進捗と直近の確認時間。判定条件には使用しない。 */
    ZigZagElliotMonitorProgress progress;

    /** 監視実行状態。 */
    bool monitoring;

    /** 新規成立の自動表示状態。 */
    bool autoOpen;

    /** 初期化済みの場合true。 */
    bool initialized;

    /** イベント処理の重複を防ぐ実行状態。 */
    bool executing;

    /** 高精度タイマーで画面変更をまとめる場合true。 */
    bool chartChangeBatchingEnabled;

    /** 画面変更の予約と1秒の監視周期。 */
    ElliotChartRedrawSchedule chartRedrawSchedule;

    /** 巡回位置・時間制限・分析件数の担当。 */
    ZigZagElliotMonitorScanCycle scanCycle;

    /** 同じM1枠の全件完了後に表示する1通貨の選定担当。 */
    ZigZagElliotMonitorSelection selection;

    /** 最後に判定・データ確認を試みたサーバー時刻。 */
    datetime lastEvaluationTime;

    /** 前回表示した管理チャート数。参照失敗は-1。 */
    int lastOpenCount;

    /** 診断ログ。 */
    Logger logger;

    /**
     * 通貨名に紐付くボタンから、判定状態と独立してM1チャートを表示する。
     * 表示順が変わっても押した通貨を使い、成立時刻・回数・初回状態は変更しない。
     */
    void openManualChart(const string fromObjectName) {
        if (this.selectedStates == NULL) {
            return;
        }

        for (int i = 0; i < this.selectedStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = this.selectedStates.At(i);
            if (state == NULL || fromObjectName != this.view.getChartButtonName(state.canonicalSymbolName)) {
                continue;
            }

            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            if (state.symbolName == "") {
                string resolvedSymbol = PriceHistorySymbolResolver::resolve(state.canonicalSymbolName);
                if (resolvedSymbol != "") {
                    state.symbolName = resolvedSymbol;
                    state.marketContext.setSymbolName(resolvedSymbol);
                }
            }

            if (state.symbolName == "") {
                state.chartStatus = "手動 銘柄なし";
            } else {
                string status = this.chartManager.openManual(state.symbolName);
                state.chartStatus = "手動 " + status;
                this.selection.recordDisplay(state.canonicalSymbolName, status);
            }

            this.logger.info(__FUNCTION__, "手動表示結果。symbol=" + state.canonicalSymbolName
                + " actualSymbol=" + state.symbolName + " status=" + state.chartStatus);
            this.updateView();

            return;
        }
    }

    /**
     * 全28通貨の軽い状態を正規名順に所有し、選択した集合だけを監視対象へ登録する。
     * 非対象の銘柄を気配値へ追加しないよう、銘柄解決は評価・手動表示まで行わない。
     */
    bool buildTargets() {
        return this.targetRegistry.buildTargets() && this.applyTargetMode(this.config.targetMode);
    }

    /**
     * 対象管理での切替成功後に、借用一覧・進捗・巡回位置を更新する。
     * 準備に失敗した場合は現在の選択と表示状態を変更しない。
     */
    bool applyTargetMode(const ENUM_ZIGZAG_MONITOR_TARGET fromTargetMode) {
        if (!ZigZagElliotMonitorTarget::isValid(fromTargetMode)) {
            return false;
        }

        if (this.selectedStates != NULL && this.config.targetMode == fromTargetMode) {
            return true;
        }

        if (!this.targetRegistry.applyTargetMode(fromTargetMode)) {
            return false;
        }

        this.selectedStates = this.targetRegistry.getSelectedStates();
        this.progress.reset();
        this.lastEvaluationTime = 0;
        for (int i = 0; i < this.selectedStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = this.selectedStates.At(i);
            if (state != NULL && state.result.evaluatedAtSrv > this.lastEvaluationTime) {
                this.lastEvaluationTime = state.result.evaluatedAtSrv;
                this.progress.lastSymbol = state.canonicalSymbolName;
                this.progress.lastDurationMs = state.result.durationMs;
            }
        }

        this.config.targetMode = fromTargetMode;
        this.scanCycle.reset();
        this.selection.reset();

        return true;
    }

    /**
     * 確認済み件数と判定対象足をリセットし、シグナル回数を保持して現在の足を再確認する。
     */
    void resetBaselines() {
        if (this.selectedStates == NULL) {
            return;
        }

        this.targetRegistry.resetSelectedForMonitoring();

        this.scanCycle.reset();
        this.progress.reset();
        this.selection.reset();
    }

    /**
     * 表示に変更がある場合だけまとめて再描画する。
     *
     * @param fromRefreshOpenCount 確認開始・完了の中間表示では保持済み枚数を使用する。
     * @param fromForceRows 操作・レイアウト変更時は全可視行を更新する。
     */
    void updateView(const bool fromRefreshOpenCount = true, const bool fromForceRows = true) {
        if (this.selectedStates == NULL) {
            return;
        }

        this.progress.updateCounts(*this.selectedStates, ZigZagElliotMonitorProgress::getCurrentBarTime());
        this.progress.selectionMessage = this.selection.message;
        if (fromRefreshOpenCount) {
            this.lastOpenCount = this.chartManager.getOpenCount();
        }

        if (this.view.update(*this.selectedStates, this.monitoring, this.autoOpen,
                this.lastOpenCount, this.config.maxOpenCharts, this.lastEvaluationTime, this.progress,
                this.config.targetMode, fromForceRows)) {
            ChartRedraw(this.chartId);
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_CONTROLLER_MQH
