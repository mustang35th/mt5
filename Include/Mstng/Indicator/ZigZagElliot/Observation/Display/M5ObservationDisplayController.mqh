//+------------------------------------------------------------------+
//|                               M5ObservationDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Observation\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarSelection.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Observation\M5ObservationSelectionLine.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationRedrawPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationUpdateCompletion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationRefreshPlan.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 表示範囲内の保存波動と、同M5時刻の通貨強弱履歴を目印・詳細パネルへ渡す。
 * Run未指定時は最新Runへ追従する。補正状態は一括で読み、前後パネルは選択時だけ復元する。
 */
class M5ObservationDisplayController : public M5ObservationUpdateCompletion {
public:
    /**
     * 未接続・未表示の状態を設定する。
     */
    M5ObservationDisplayController() {
        this.drawer = NULL;
        this.panel = NULL;
        this.statusDrawn = false;
        this.viewKept = false;
    }

    /**
     * 表示用接続と自分のオブジェクトを解放する。
     */
    ~M5ObservationDisplayController() {
        this.mouseMoveSubscription.release();
        this.releaseSource();
        if (this.drawer != NULL) {
            delete this.drawer;
            this.drawer = NULL;
        }
    }

    /**
     * 参照設定を保持する。DBが未作成でも通常の分析を停止させない。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if (!this.validateSettings(fromMarketContext.timeFrame, fromConfig)) {
            return false;
        }

        this.initializeReadSource(fromMarketContext, fromConfig);
        this.initializeRefreshState();

        return this.initializeDrawer();
    }

    /**
     * 目印非表示時は表示の維持だけを行い、タイマーや画面変更ではDBに接続しない。
     * 目印を使う場合のみ、既存の表示範囲・更新周期に従って観測を取得する。
     * @param fromRestoreMarkers 通常の読込周期・差分範囲を維持したまま分析後のマーカーを復元する。
     */
    void update(const bool fromViewChanged = false, const bool fromRestoreMarkers = false) {
        this.viewKept = false;
        this.updateTiming.begin(GetMicrosecondCount(), fromViewChanged);
        if (this.drawer == NULL) {
            return;
        }

        if (!showM5ObservationMarkers) {
            this.maintainSelection(fromViewChanged, fromRestoreMarkers);

            return;
        }

        this.loadObservations(fromViewChanged, fromRestoreMarkers, 0);
    }

    /**
     * 通常チャートと同じパネルを保存観測の表示先として接続する。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
        if (this.drawer != NULL) {
            this.drawer.setPanel(fromPanel);
        }
    }

    /**
     * 呼出元が更新直後に計測を閉じ、遅延した更新の内訳を受け取る。
     */
    string completeUpdateTiming(const ulong fromMicroseconds, const ulong fromTick) {
        return this.updateTiming.finish(fromMicroseconds, fromTick, ArraySize(this.records));
    }

    /**
     * 読込済みの表示範囲内で前後の保存時刻へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.drawer == NULL) {
            return false;
        }

        if (!showM5ObservationMarkers && this.discardInvalidSelection()) {
            return false;
        }

        bool changed = this.drawer.navigatePanel(this.records, fromDirection, this.marketContext.digits);
        if (changed) {
            this.redrawSelection();
        }

        return changed;
    }

    /**
     * パネルを閉じたときや現在表示・保存アラートへ移ったときは選択線を消す。
     */
    void syncSelectionLine() {
        datetime selected = 0;
        if (this.panel != NULL && this.panel.isVisible() && this.panel.isSavedObservationMode()) {
            selected = this.panel.getSavedTime();
        }

        if (this.selectionLine.sync(this.objectPrefix, this.marketContext.timeFrame, selected)) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 保存マーカーの削除通知を描画側へ渡し、復旧が必要か返す。
     */
    bool noticeMarkerDeletion(const string fromName) {
        if (this.selectionLine.noticeDeletion(this.objectPrefix, fromName)) {
            this.syncSelectionLine();

            return false;
        }

        return this.drawer != NULL && this.drawer.noticeMarkerDeletion(fromName);
    }

    /**
     * 分析後に選択中のパネルを同期し、マーカーの描き直しが必要か確認する。
     */
    bool canKeepAfterAnalysis() {
        if (this.drawer == NULL || this.panel == NULL) {
            DrawWorkload::recordCheck(markerRetryPanel);

            return false;
        }

        if (this.panel.isSavedObservationMode()) {
            return this.trySyncSelectedPanel(true);
        }

        return this.drawer.canKeepMarkers(true);
    }

    /**
     * DBを読み直さずに再開できる座標変換が残っているか返す。
     */
    bool hasMarkerSlice() {
        return this.drawer != NULL && this.drawer.hasMarkerSlice();
    }

    /**
     * 保持できる選択のままパネルを操作した場合は、補正と前後移動の可否だけを同期する。
     * 閉じた場合は背後のホバーを再判定し、現在表示へ戻した場合は選択色を解除する。
     */
    void redrawAfterPanelAction() {
        this.viewKept = false;
        if (this.drawer != NULL && this.panel != NULL && this.panel.isVisible()
                && !Util::isStrategyTester() && this.trySyncSelectedPanel(false)) {
            return;
        }

        this.redraw();
    }

    /**
     * 取得済みの保存値だけを再描画する。
     * @param fromResume 通常更新の合間に座標変換だけを続ける場合は補正詳細を再取得しない。
     */
    void redraw(const bool fromResume = false) {
        this.viewKept = false;
        if (this.drawer != NULL) {
            this.syncSelectionLine();
            if (showM5ObservationMarkers && !fromResume) {
                this.updateSavedCorrection();
            }

            this.updateTiming.enter(observationDraw, GetMicrosecondCount());
            bool success = this.drawer.draw(this.records, this.status, this.marketContext.digits, this.updateTiming.getDrawTiming());
            // 準備失敗で旧マーカーを消した場合や、一部だけ反映した場合も描画を要求する。
            this.statusDrawn = success;
            if (!success || this.drawer.needsRedraw()) {
                DrawChartRedrawBatch::request(0);
            }

            this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        }
    }

    /**
     * 描画済みの目印に重なった時だけ、保存値の色付き説明を更新する。
     * DBの追加取得やチャート時系列の参照は行わない。
     */
    void onMouseMove(const int fromX, const int fromY) {
        if (showM5ObservationMarkers && this.drawer != NULL && this.drawer.onMouseMove(fromX, fromY, this.records)) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * パネルとサブウィンドウを除くチャートクリックで保存観測を開く。
     */
    bool onBarClick(const int fromX, const int fromY) {
        if (this.drawer == NULL || this.panel == NULL || this.panel.containsPoint(fromX, fromY)) {
            return false;
        }

        ENUM_TIMEFRAMES period = this.marketContext.timeFrame;
        datetime bar = M5ObservationBarSelection::clickedBar(period, fromX, fromY);
        if (bar <= 0) {
            return false;
        }

        this.updateTiming.begin(GetMicrosecondCount(), false);
        if (!showM5ObservationMarkers) {
            this.discardInvalidSelection();
            if (!this.loadObservations(true, false, bar)) {
                return this.finishBarClick(bar, false);
            }
        }

        this.updateTiming.enter(observationSelection, GetMicrosecondCount());
        bool selected = this.drawer.selectBar(this.records, period, bar, this.marketContext.digits);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (selected) {
            this.savedCorrection.invalidate();
            this.redrawSelection();
        } else if (!showM5ObservationMarkers) {
            this.redraw();
        }

        return this.finishBarClick(bar, selected);
    }

    /**
     * 自分の目印だけを選択し、次の描画でその一件の補正読込を許可する。
     */
    bool onObjectClick(const string fromObjectName) {
        if (!showM5ObservationMarkers || this.drawer == NULL) {
            return false;
        }

        bool selected = this.drawer.onObjectClick(fromObjectName, this.records, this.status, this.marketContext.digits);
        if (selected) {
            this.savedCorrection.invalidate();
        }

        return selected;
    }

    /**
     * 今回の画面変更で価格・座標・選択状態を確認し、既存の配置を維持した場合だけtrue。
     */
    bool keptChartView() const { return this.viewKept; }

    /**
     * 旧世代の回収時に保護する描画名の接頭辞を返す。
     */
    string getObjectPrefix() const { return this.objectPrefix; }

private:
    /** 状態欄を一度以上正常に描画できた場合true。 */
    bool statusDrawn;

    /** マーカーの描画待ちに影響されない選択足の縦線。 */
    M5ObservationSelectionLine selectionLine;

    /** 描画先に渡した現在の世代。 */
    string objectPrefix;

    /** 直前の画面変更で配置を維持した場合true。 */
    bool viewKept;

    /** 通常表示と共用するパネルへの非所有参照。 */
    DrawElliotPanel *panel;

    /** このインスタンスが所有する目印・パネル。 */
    DrawZigZagElliotM5Observations *drawer;

    /**
     * 読込失敗時も計測を閉じ、パネル選択の結果をそのまま返す。
     */
    bool finishBarClick(const datetime fromBar, const bool fromSelected) {
        ulong finished = GetMicrosecondCount();
        Logger logger(this.marketContext, LOG_INFO);
        logger.info(__FUNCTION__, this.updateTiming.finishClick(finished, ArraySize(this.records),
            TimeToString(fromBar, TIME_DATE | TIME_MINUTES), (int)fromSelected));

        return fromSelected;
    }

    /**
     * 目印の選択と配置に変化がない場合も、選択中の補正とパネル更新は継続する。
     */
    bool trySyncSelectedPanel(const bool fromAnalysis) {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()
                || !this.drawer.canKeepMarkers(fromAnalysis, true, this.status)) {
            return false;
        }

        if (showM5ObservationMarkers) {
            this.updateSavedCorrection();
        }

        this.updateTiming.enter(observationDraw, GetMicrosecondCount());
        if (this.drawer.syncSelectedPanel(this.records, this.marketContext.digits)) {
            DrawChartRedrawBatch::request(0);
        }

        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        DrawWorkload::recordCheck(markerPanelOnly);

        return true;
    }

    /**
     * 選択時刻を二分探索し、補正DBへの照会を表示中の一件に限定する。
     */
    void updateSavedCorrection() {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return;
        }

        int first = M5ObservationRecordSearch::findRecordIndex(this.records, this.panel.getSavedTime());
        if (first < 0) {
            return;
        }

        this.updateTiming.enter(observationDbCorrection, GetMicrosecondCount());
        M5ObservationReadSource source;
        this.prepareReadSource(source);
        this.savedCorrection.update(this.records[first], source, this.reader, this.panel);
    }

    /**
     * DBを開かずに対象時間足、ファイル名、Run IDを検証する。
     */
    bool validateSettings(const ENUM_TIMEFRAMES fromTimeFrame, const ZigZagElliotConfig &fromConfig) {
        return ZigZagElliotConfig::supportsM5ObservationDisplay(fromTimeFrame)
            && fromConfig.m5ObservationDisplayFileName != "" && fromConfig.m5ObservationDisplayRunId >= 0;
    }

    /**
     * 描画先を作成できた場合だけ詳細の取得先を接続し、マウス移動を購読する。
     */
    bool initializeDrawer() {
        this.objectPrefix = M5ObservationObjectName::createPrefix();
        this.drawer = new DrawZigZagElliotM5Observations(0, this.objectPrefix);
        if (this.drawer != NULL) {
            this.drawer.setDetailSource(GetPointer(this.reader));
            if (showM5ObservationMarkers) {
                this.mouseMoveSubscription.acquire(ChartID());
            } else {
                this.reader.setNavigationSeconds(MathMax(300, PeriodSeconds(this.marketContext.timeFrame)));
            }
        }

        return this.drawer != NULL;
    }

    /**
     * 選択した観測の補正だけを取得して表示を同期する。
     */
    void redrawSelection() {
        if (!showM5ObservationMarkers) {
            this.updateSavedCorrection();
        }

        this.redraw();
    }

    /**
     * 表示中の記録は最後のクリック時点で固定し、状態欄の欠落や画面変更だけを反映する。
     */
    void maintainSelection(const bool fromViewChanged, const bool fromRestore) {
        if (this.discardInvalidSelection()) {
            return;
        }

        if (fromRestore || !this.statusDrawn || (fromViewChanged && !this.drawer.canKeepMarkers())
                || (!fromViewChanged && this.drawer.checkMarkerObjects())) {
            this.redraw();
        } else {
            this.viewKept = fromViewChanged;
        }
    }

    /**
     * 口座変更・時刻巻戻り後は、前の参照元の記録から移動させない。
     */
    bool discardInvalidSelection() {
        if (ArraySize(this.records) == 0 && !this.readState.getConnected()
                && (this.panel == NULL || !this.panel.isSavedObservationMode())) {
            return false;
        }

        if (!this.hasObservationSourceChanged() && TimeCurrent() >= this.readState.getLastKnownTime()) {
            return false;
        }

        if (this.panel != NULL && this.panel.isSavedObservationMode()) {
            bool wasVisible = this.panel.isVisible();
            this.panel.showLive();
            if (!wasVisible) {
                this.panel.setVisible(false);
            }
        }

        this.resetSource();
        this.readState.resetRange();
        this.clearDisplay(M5ObservationDisplayStatus::waiting());

        return true;
    }

    /**
     * 目印の定期更新と明示選択で同じ読込・差分反映を使う。
     * 選択時は対象足を決定してから一度だけ描画する。
     */
    bool loadObservations(const bool fromViewChanged, const bool fromRestoreMarkers, const datetime fromSelectedBar) {
        bool fromClick = fromSelectedBar > 0;
        M5ObservationRefresh refresh;
        refresh.selectedBar = fromSelectedBar;
        bool restore = fromRestoreMarkers || this.drawer.hasPendingProjection();
        if (!this.prepareObservationRead(fromViewChanged, refresh, restore, fromClick)) {
            return false;
        }

        datetime barTimes[];
        if (!M5ObservationDisplayUpdate::prepareReuseRange(this.marketContext, this.records, refresh, barTimes)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);

            return false;
        }

        M5ObservationReadSource source;
        this.prepareReadSource(source);

        M5ObservationHistoryRecord saved[];
        string error = "";
        if (!this.readObservations(source, refresh, saved, error)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DATABASE, error);

            return false;
        }

        if (refresh.reused) {
            bool correctionRedrawRequired = this.completeObservationUpdate(source, refresh, false, this.drawer);
            if (fromClick) {
                return true;
            }

            if (!restore && !correctionRedrawRequired && !fromViewChanged && !Util::isStrategyTester()
                    && this.trySyncSelectedPanel(false)) {
                return true;
            }

            this.applyMarkerAction(M5ObservationRedrawPolicy::resolveReuse(this.drawer, restore,
                correctionRedrawRequired, fromViewChanged));

            return true;
        }

        if (!this.applyObservations(source, refresh, saved, barTimes)) {
            return false;
        }

        if (!fromClick) {
            this.redraw();
        }

        return true;
    }

    /**
     * 表示範囲と更新時刻を確認する。差分開始位置は前回の範囲を上書きする前に決める。
     *
     * @return 今回DBの更新確認へ進む場合はtrue。
     */
    bool prepareObservationRead(const bool fromViewChanged, M5ObservationRefresh &fromRefresh,
            const bool fromRestoreMarkers, const bool fromClick) {
        M5ObservationRefreshPlan plan;
        ENUM_M5_OBSERVATION_PLAN_STATUS planStatus = this.prepareObservationPlan(fromViewChanged, fromRefresh, plan);
        if (planStatus == M5_OBSERVATION_PLAN_WAIT_CHART) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_CHART);

            return false;
        }

        if (planStatus == M5_OBSERVATION_PLAN_SKIP) {
            if (fromRestoreMarkers) {
                this.redraw();
            }

            return false;
        }

        // 明示的な選択では定期確認の待機時間を適用せず、口座変更・巻戻り時のリセットは維持する。
        if (fromClick && plan.action != M5_OBSERVATION_READ_RESET) {
            plan.action = M5_OBSERVATION_READ_FETCH;
        }
        if (!this.applyObservationReadAction(plan.action, plan.rangeChanged, fromRestoreMarkers)) {
            return false;
        }

        fromRefresh.h1Display = this.marketContext.timeFrame == PERIOD_H1;
        plan.beginAttempt(this.readState, fromRefresh, ArraySize(this.records));

        return true;
    }

    /**
     * 更新方針に従い、既存表示の再描画・読込延期・参照元の初期化を行う。
     * @return 今回の読込試行を開始する場合だけtrue。
     */
    bool applyObservationReadAction(const ENUM_M5_OBSERVATION_READ_ACTION fromAction, const bool fromRangeChanged,
            const bool fromRestoreMarkers) {
        if (fromAction == M5_OBSERVATION_READ_RESET) {
            this.resetSource();

            return true;
        }

        if (fromAction == M5_OBSERVATION_READ_FETCH) {
            return true;
        }

        this.applyMarkerAction(M5ObservationRedrawPolicy::resolveWithoutRead(fromAction, this.drawer,
            fromRestoreMarkers, fromRangeChanged, this.updateTiming));

        return false;
    }

    /**
     * 判定済みの表示処理を適用する。巡回確認だけのときは表示維持を通知しない。
     */
    void applyMarkerAction(const ENUM_M5_MARKER_ACTION fromAction) {
        if (fromAction == M5_MARKER_ACTION_KEEP_VIEW) {
            this.viewKept = true;
        } else if (fromAction == M5_MARKER_ACTION_REDRAW) {
            this.redraw();
        } else if (fromAction == M5_MARKER_ACTION_WAIT_RANGE) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_RANGE);
        }
    }

    /**
     * 読み取った観測を表示足へ統合し、成功後にだけ差分情報を確定して通貨強弱を反映する。
     * 表示足や配列の準備に失敗した場合は古い表示を消して次回の再取得に備える。
     */
    bool applyObservations(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const M5ObservationHistoryRecord &fromSaved[], datetime &fromBarTimes[]) {
        this.drawer.invalidateHourRepresentatives();
        if (ArraySize(fromBarTimes) == 0
                && !M5ObservationDisplayUpdate::prepareDisplayBarTimes(this.marketContext, fromRefresh, fromBarTimes)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);

            return false;
        }

        bool updateInPlace = false;
        ENUM_M5_OBSERVATION_UPDATE_RESULT updateResult = M5ObservationDisplayUpdate::applyRecords(
            this.readState.getResolvedRunId(), fromRefresh, fromBarTimes, fromSaved,
            this.records, this.recordCounts, updateInPlace);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (updateResult != M5_OBSERVATION_UPDATE_OK) {
            this.recoverDisplay(M5ObservationDisplayUpdate::recoveryReason(updateResult));

            return false;
        }

        this.completeObservationUpdate(fromSource, fromRefresh, updateInPlace, this.drawer);

        return true;
    }

    /**
     * 表示足を決められないときだけ範囲を解除し、次のイベントで取得し直す。
     * 範囲変更の読込延期・前回配列の退避失敗・DB読込失敗は読込間隔を維持する。
     * DB接続の解放は読込元が担当する。
     */
    void recoverDisplay(const ENUM_M5_OBSERVATION_RECOVERY fromReason, const string fromError = "") {
        string message = M5ObservationDisplayStatus::recoveryMessage(fromReason, fromError);
        if (message == "") {
            return;
        }

        this.clearDisplay(message);
        this.finishRecovery(fromReason);
    }

    /**
     * 失敗・準備待ちを記録なしと混同せず、古い保存値と選択パネルを消す。
     */
    void clearDisplay(const string fromStatus) {
        if (this.drawer != NULL) {
            this.drawer.invalidateHourRepresentatives();
            this.drawer.invalidateSavedPanel();
        }

        if (this.clearReadResult(fromStatus)) {
            this.redraw();
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
