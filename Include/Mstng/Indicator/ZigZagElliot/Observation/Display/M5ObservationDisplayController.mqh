//+------------------------------------------------------------------+
//|                               M5ObservationDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Observation\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarSelection.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Observation\M5ObservationSelectionLine.mqh>
#include <Mstng\Draw\Observation\M5ObservationSelectionTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationUpdateCompletion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 表示範囲内の保存波動と、同M5時刻の通貨強弱履歴を詳細パネルへ渡す。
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

        return this.initializeDrawer();
    }

    /**
     * タイマーや画面変更ではDBに接続せず、選択と状態欄を維持する。
     * @param fromRestoreStatus 分析後の状態欄を復元する場合true。
     */
    void update(const bool fromViewChanged = false, const bool fromRestoreStatus = false) {
        this.viewKept = false;
        this.updateTiming.begin(GetMicrosecondCount(), fromViewChanged);
        if (this.drawer == NULL) {
            return;
        }

        this.maintainSelection(fromViewChanged, fromRestoreStatus);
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

        if (this.discardInvalidSelection()) {
            return false;
        }

        datetime switchedBar = 0;
        int index = this.drawer.navigationTarget(this.records, fromDirection);
        if (index >= 0 && index < ArraySize(this.records) && this.mixedYears) {
            datetime target = this.records[index].barTime;
            if (DatabaseYear::resolve(target, this.firstYear) != this.selectedYear) {
                this.updateTiming.begin(GetMicrosecondCount(), false);
                if (!this.loadObservations(target)) {
                    return this.finishBarClick(target, false);
                }

                switchedBar = target;
                index = M5ObservationBarSelection::findBar(this.records, this.marketContext.timeFrame, target);
                this.savedCorrection.invalidate();
            }
        }

        bool changed = this.selectRecord(index);
        if (changed) {
            this.redrawSelection(index);
        }

        if (switchedBar > 0) {
            return this.finishBarClick(switchedBar, changed);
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

        bool moved = this.selectionLine.sync(this.objectPrefix, this.marketContext.timeFrame, selected);
        bool updated = this.selectionTime.sync(this.objectPrefix, this.selectionLine.getDrawnBar());
        if (moved || updated) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 保存観測の削除通知を描画側へ渡し、復旧が必要か返す。
     */
    bool noticeObservationDeletion(const string fromName) {
        if (this.selectionLine.noticeDeletion(this.objectPrefix, fromName)
                || this.selectionTime.noticeDeletion(this.objectPrefix, fromName)) {
            this.syncSelectionLine();

            return false;
        }

        return this.drawer != NULL && this.drawer.noticeObservationDeletion(fromName);
    }

    /**
     * 分析後に選択中のパネルを同期し、状態欄の描き直しが必要か確認する。
     */
    bool canKeepAfterAnalysis() {
        if (this.drawer == NULL || this.panel == NULL) {
            DrawWorkload::recordCheck(statusRetryPanel);

            return false;
        }

        if (this.panel.isSavedObservationMode()) {
            return this.trySyncSelectedPanel(true);
        }

        return this.drawer.canKeepStatus(true);
    }

    /**
     * 選択が変わらない操作では、状態欄を維持して前後移動の可否を同期する。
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
     */
    void redraw(const int fromSelectedIndex = -1) {
        this.viewKept = false;
        if (this.drawer != NULL) {
            this.syncSelectionLine();

            this.updateTiming.enter(observationDraw, GetMicrosecondCount());
            bool success = this.drawer.draw(this.records, this.status, this.updateTiming.getDrawTiming(),
                fromSelectedIndex);
            this.statusDrawn = success;
            if (!success || this.drawer.needsRedraw()) {
                DrawChartRedrawBatch::request(0);
            }

            this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        }
    }

    /**
     * パネルとサブウィンドウを除くチャートクリックで保存観測を開く。
     */
    bool onBarClick(const int fromX, const int fromY) {
        if (this.drawer == NULL || this.panel == NULL || this.panel.containsPoint(fromX, fromY)) {
            return false;
        }

        return this.showBar(M5ObservationBarSelection::clickedBar(this.marketContext.timeFrame, fromX, fromY));
    }

    /**
     * ローソク足または保存アラートの足から、対応する保存観測を選択する。
     */
    bool showBar(const datetime bar) {
        ENUM_TIMEFRAMES period = this.marketContext.timeFrame;
        if (this.drawer == NULL || this.panel == NULL || bar <= 0) {
            return false;
        }

        this.updateTiming.begin(GetMicrosecondCount(), false);
        this.discardInvalidSelection();
        if (!this.loadObservations(bar)) {
            return this.finishBarClick(bar, false);
        }

        this.updateTiming.enter(observationSelection, GetMicrosecondCount());
        int index = M5ObservationBarSelection::findBar(this.records, period, bar);
        bool selected = this.selectRecord(index);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (selected) {
            this.savedCorrection.invalidate();
            this.redrawSelection(index);
        } else {
            this.redraw();
        }

        return this.finishBarClick(bar, selected);
    }

    /**
     * 今回の画面変更で状態欄の寸法と選択状態を確認し、既存の配置を維持した場合だけtrue。
     */
    bool keptChartView() const { return this.viewKept; }

    /**
     * 旧世代の回収時に保護する描画名の接頭辞を返す。
     */
    string getObjectPrefix() const { return this.objectPrefix; }

private:
    /**
     * クリック・前後移動の対象だけに通貨強弱を反映して保存パネルを開く。
     */
    bool selectRecord(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.records)) {
            return false;
        }

        M5ObservationHistoryStrength strength;
        if (this.records[fromIndex].id > 0) {
            datetime bar = this.records[fromIndex].barTime;
            this.updateTiming.enter(observationStrength, GetMicrosecondCount());
            if (this.strengthLoader.update(this.config, this.marketContext.symbolName,
                    bar, this.readState.getLastKnownTime(), strength)) {
                this.drawer.invalidateSavedPanel(bar, bar + 1);
            }
        } else {
            strength.clear();
        }

        this.updateTiming.enter(observationSelection, GetMicrosecondCount());
        this.drawer.showRecord(this.records, fromIndex, this.marketContext.digits, strength);

        return true;
    }

    /** 状態欄を一度以上正常に描画できた場合true。 */
    bool statusDrawn;

    /** 保存観測の選択足の縦線。 */
    M5ObservationSelectionLine selectionLine;

    /** 選択線の下部に表示する日本時間とサーバー時間。 */
    M5ObservationSelectionTime selectionTime;

    /** 描画先に渡した現在の世代。 */
    string objectPrefix;

    /** 直前の画面変更で配置を維持した場合true。 */
    bool viewKept;

    /** 通常表示と共用するパネルへの非所有参照。 */
    DrawElliotPanel *panel;

    /** このインスタンスが所有する状態欄とパネル連携。 */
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
     * 表示を維持できる場合は選択中のパネルだけを同期する。
     */
    bool trySyncSelectedPanel(const bool fromAnalysis) {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()
                || !this.drawer.canKeepStatus(fromAnalysis, true, this.status)) {
            return false;
        }

        this.updateTiming.enter(observationDraw, GetMicrosecondCount());
        if (this.drawer.syncSelectedPanel(this.records)) {
            DrawChartRedrawBatch::request(0);
        }

        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        DrawWorkload::recordCheck(statusPanelOnly);

        return true;
    }

    /**
     * 選択した添字と時刻を照合し、補正DBへの照会を表示中の一件に限定する。
     */
    void updateSavedCorrection(const int fromSelectedIndex) {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return;
        }

        int first = M5ObservationRecordSearch::findRecordIndex(this.records, this.panel.getSavedTime(), fromSelectedIndex);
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
            && (!fromConfig.m5ObservationYearly || fromConfig.m5ObservationDisplayTesterData
                || Util::isStrategyTester() || DatabaseYear::validStart(fromConfig.m5ObservationFirstYear))
            && fromConfig.m5ObservationDisplayFileName != "" && fromConfig.m5ObservationDisplayRunId >= 0;
    }

    /**
     * 描画先を作成できた場合だけ詳細の取得先と一覧の取得間隔を設定する。
     */
    bool initializeDrawer() {
        this.objectPrefix = M5ObservationObjectName::createPrefix();
        this.drawer = new DrawZigZagElliotM5Observations(0, this.objectPrefix);
        if (this.drawer != NULL) {
            this.drawer.setDetailSource(GetPointer(this.reader));
            this.reader.setNavigationSeconds(MathMax(M5_BAR_SECONDS, PeriodSeconds(this.marketContext.timeFrame)));
        }

        return this.drawer != NULL;
    }

    /**
     * 選択した観測の補正だけを取得して表示を同期する。
     */
    void redrawSelection(const int fromIndex) {
        this.updateSavedCorrection(fromIndex);
        this.redraw(fromIndex);
    }

    /**
     * 表示中の記録は最後のクリック時点で固定し、状態欄の欠落や画面変更だけを反映する。
     */
    void maintainSelection(const bool fromViewChanged, const bool fromRestore) {
        if (this.discardInvalidSelection()) {
            return;
        }

        if (fromRestore || !this.statusDrawn || (fromViewChanged && !this.drawer.canKeepStatus(false,
                this.panel != NULL && this.panel.isSavedObservationMode(), this.status))
                || (!fromViewChanged && this.drawer.isStatusMissing())) {
            this.redraw();
        } else {
            if (this.selectionTime.needsLayout()) {
                this.syncSelectionLine();
            }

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
     * 指定された足を中心に保存観測を取得し、表示配列へ反映する。
     * 選択時は対象足を決定してから一度だけ描画する。
     */
    bool loadObservations(const datetime fromSelectedBar) {
        if (fromSelectedBar <= 0) {
            return false;
        }

        M5ObservationRefresh refresh;
        refresh.selectedBar = fromSelectedBar;
        if (!this.prepareObservationRead(refresh)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_CHART);

            return false;
        }

        datetime barTimes[];
        if (!M5ObservationDisplayUpdate::prepareReuseRange(this.marketContext, this.records, refresh, barTimes)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);

            return false;
        }

        M5ObservationReadSource source;
        this.prepareReadSource(source);

        M5ObservationSummary saved[];
        string error = "";
        if (this.firstYear > 0 && this.selectedYear == 0 && !this.config.m5ObservationReadLegacy) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DATABASE, "旧DBの参照は無効です");

            return false;
        }

        bool success = false;
        if (this.mixedYears) {
            success = this.readYearRanges(refresh, saved, error);
        } else {
            success = this.readObservations(source, refresh, saved, error);
        }

        if (!success) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DATABASE, error);

            return false;
        }

        if (refresh.reused) {
            this.completeObservationUpdate(source, refresh, false, this.drawer);

            return true;
        }

        return this.applyObservations(source, refresh, saved, barTimes);
    }

    /**
     * 読み取った観測を表示足へ統合し、成功後にだけ差分情報を確定して通貨強弱を反映する。
     * 表示足や配列の準備に失敗した場合は古い表示を消して次回の再取得に備える。
     */
    bool applyObservations(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const M5ObservationSummary &fromSaved[], datetime &fromBarTimes[]) {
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
            this.drawer.invalidateSavedPanel();
        }

        if (this.clearReadResult(fromStatus)) {
            this.redraw();
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
