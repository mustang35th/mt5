//+------------------------------------------------------------------+
//|                                              DrawElliotPanel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\ElliotPanelClickHandler.mqh>
#include <Mstng\Draw\Panel\ElliotPanelContent.mqh>
#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDataState.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDeletions.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDisplayDataResolver.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDrawState.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelGeneration.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\ElliotPanelMessage.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Draw\Panel\ElliotPanelRowSelection.mqh>
#include <Mstng\Draw\Panel\ElliotPanelStatistics.mqh>
#include <Mstng\Draw\Panel\ElliotPanelWarningBuilder.mqh>
#include <Mstng\Draw\Panel\ElliotPanelWidthPreference.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelDetailView.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelHeaderView.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelStrengthView.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelTableView.mqh>

/**
 * 現在値と保存波動を一枚で切り替える「波動パネル」。
 * 波動詳細パネル・通貨強弱パネル・履歴操作パネルを同じ枠内に配置する。
 * データ取得・分析は行わず、表示内容と選択・開閉状態を独立して保持する。
 */
class DrawElliotPanel {
public:
    /**
     * 現在モード・一覧表示で初期化する。
     */
    DrawElliotPanel(const long fromChartId, const string fromPrefix) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.elements.objectPrefix = fromPrefix;
        this.elements.objects = new DrawChartObjectRegistry(true);
        this.liveRefresh = false;
        this.clockPending = false;
        this.drawState.initialize();
        this.dataState.initialize();
        this.distributedChecks = false;
        this.redrawAfterRecovery = false;
        this.hiddenCleanupComplete = false;
        this.panelLeft = 0;
        this.panelTop = 0;
        this.topOffset = 12;
        this.bottomReservedHeight = 0;
        this.detailFallbackLeft = 0;
        this.panelWidth = 0;
        this.panelHeight = 0;
        this.elements.drawingSucceeded = true;
    }

    /**
     * 自分が所有するパネルだけを解放する。
     */
    ~DrawElliotPanel() {
        this.clear();
        if (this.elements.objects != NULL) {
            delete this.elements.objects;
        }
    }

    /**
     * 最新表示値を更新する。保存表示中は保存内容と選択状態を変えない。
     */
    bool updateLive(const ElliotPanelData &fromData) {
        this.liveRefresh = this.distributedChecks && this.controls.visible && !this.controls.savedMode
            && ElliotPanelContent::sameBody(this.dataState.liveData, fromData);
        if (!this.liveRefresh) {
            DrawWorkload::recordCheck(panelLiveChanged);
            this.drawState.invalidateDraw();
            this.dataState.liveData = fromData;
        } else if (this.dataState.liveData.headerTime != fromData.headerTime
                || this.dataState.liveData.metadata != fromData.metadata) {
            if (fromData.headerTime == "" || fromData.metadata == "" || this.dataState.liveComparison.available) {
                DrawWorkload::recordCheck(panelClockChanged);
                this.drawState.invalidateDraw();
            } else {
                this.clockPending = true;
            }

            this.dataState.liveData.headerTime = fromData.headerTime;
            this.dataState.liveData.metadata = fromData.metadata;
        }

        if (this.controls.savedMode || !this.controls.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 最新の判定比較を値コピーする。updateLiveと同じ更新区間で呼び、描画は最後にまとめる。
     */
    void updateLiveComparison(const ElliotPanelComparisonData &fromData) {
        if (this.distributedChecks && this.dataState.canReuseLiveComparison(fromData, this.controls)) {
            return;
        }

        DrawWorkload::recordCheck(panelComparisonChanged);
        bool reset = this.dataState.updateLiveComparison(fromData);
        bool changed = reset && this.controls.selectLiveMode(ELLIOT_PANEL_ANALYSIS_CURRENT);
        this.drawState.invalidateComparison(changed);
    }

    /**
     * 表示中の保存観測と一致する比較だけを使用する。
     */
    bool hasSavedComparison() {
        return this.dataState.hasSavedComparison(this.controls.savedMode);
    }

    /**
     * 保存観測の選択時は補正成功なら補正後を優先し、同じ観測の再描画では手動選択を保つ。
     */
    void updateSavedComparison(const ElliotPanelComparisonData &fromData, const bool fromSelectionChanged = false) {
        bool reset = this.dataState.updateSavedComparison(fromData, fromSelectionChanged);
        bool corrected = ElliotPanelDisplayDataResolver::showsCorrected(fromData.available);
        bool changed = reset && this.controls.selectSavedCorrection(corrected);
        this.drawState.invalidateComparison(changed);

        if (this.controls.savedMode && this.controls.visible) {
            this.drawState.setPending(true);
        }
    }

    /**
     * 保存キャッシュだけを更新し、開閉・展開・表示モードを維持する。
     */
    bool updateSaved(const ElliotPanelData &fromData) {
        this.drawState.invalidateDraw();
        this.dataState.savedData = fromData;
        if (this.isLiveMode() || !this.controls.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 保存値へ切り替える。初回だけ詳細を展開し、前後移動では展開状態を保つ。
     */
    bool showSaved(const ElliotPanelData &fromData) {
        this.drawState.invalidateLayout();
        this.controls.showSaved(fromData);
        this.dataState.selectSaved(fromData);

        return this.draw();
    }

    /**
     * 最新のキャッシュへ戻り、選択時間足と展開状態を維持する。
     */
    bool showLive() {
        this.drawState.invalidateLayout();
        this.controls.showLive();

        return this.draw();
    }

    /**
     * 通常版だけで幅切替を有効にする。端末を終了するまでは同じチャートの選択を再利用する。
     */
    void enableWidthSwitch(const string fromKey) {
        this.drawState.invalidateDraw();
        this.controls.widthSwitch = true;
        this.controls.compact = this.widthPreference.loadCompact(fromKey);
    }

    /**
     * パネルの表示・非表示を切り替える。
     */
    void setVisible(const bool fromVisible) {
        this.drawState.invalidateDraw();
        this.controls.visible = fromVisible;
        this.draw();
    }

    /**
     * 詳細欄の展開状態を設定する。
     */
    void setExpanded(const bool fromExpanded) {
        this.drawState.invalidateLayout();
        this.controls.expanded = fromExpanded;
        this.draw();
    }

    /**
     * パネルの表示状態を返す。
     */
    bool isVisible() { return this.controls.visible; }

    /**
     * 詳細欄の展開状態を返す。
     */
    bool isExpanded() { return this.controls.expanded; }

    /**
     * 保存表示中の場合trueを返す。
     */
    bool isSavedMode() { return this.controls.savedMode; }

    /**
     * パネルの開閉にかかわらず現在値を選択中の場合true。
     */
    bool isLiveMode() { return !this.isSavedMode(); }

    /**
     * 現在パネルで判定時の元波動を明示選択している場合だけチャートも切り替える。
     */
    bool isOriginalWaveSelected() {
        return this.controls.visible && !this.controls.savedMode && this.dataState.liveComparison.available
            && ElliotPanelDisplayDataResolver::showsOriginal(this.controls.liveAnalysisMode);
    }

    /**
     * 保存表示または現在パネルの「元」「補正後」を選択中の場合true。
     */
    bool isAutoReturnTarget() {
        return this.isSavedMode() || this.controls.isManualComparison();
    }

    /**
     * 保存観測を選択中の場合true。現在値でもアラートIDは0になるためモードも確認する。
     */
    bool isSavedObservationMode() { return this.isSavedMode() && this.dataState.savedData.savedAlertId == 0; }

    /**
     * DBアラートを選択中の場合true。
     */
    bool isSavedAlertMode() { return this.isSavedMode() && this.dataState.savedData.savedAlertId > 0; }

    /**
     * 保存観測の前後移動条件を返す。0は全件、-1は補正成功、正数は補正対象足。
     */
    int getSavedCorrectionFilter() {
        return this.controls.getSavedCorrectionFilter();
    }

    /**
     * 現在用の分析行があり、最新表示へ戻せる場合true。
     */
    bool canReturnToLive() {
        return this.dataState.liveData.rowCount > 0 && (this.isLiveMode() || this.dataState.savedData.allowLive);
    }

    /**
     * 通常版の対象足に保存アラートの表示切替を用意する。
     */
    void enableAlertFilter(const bool fromEntryOnly, const bool fromEnabled = true, const bool fromFixed = false) {
        this.controls.alertHidden = !fromEnabled;
        this.controls.alertEntryFixed = fromFixed;
        this.controls.alertFilterEnabled = true;
        this.controls.alertEntryOnly = fromFixed || fromEntryOnly;
        this.drawState.invalidateDraw();
    }

    /**
     * 同じ足で選べる保存データが変わったときだけ補足行を更新する。
     */
    void setAlertSource(const int fromCount) {
        if (this.controls.alertSourceCount == fromCount) {
            return;
        }

        this.controls.alertSourceCount = fromCount;
        this.drawState.invalidateDraw();
        if (this.isSavedMode() && this.isVisible()) {
            this.draw();
        }
    }

    /**
     * 表示対象の時間足でOFF以外が選択されている場合true。
     */
    bool isAlertEnabled() { return this.controls.alertFilterEnabled && !this.controls.alertHidden; }

    /**
     * 保存アラートの表示をENTRYに限定する場合true。
     */
    bool isAlertEntryOnly() { return this.controls.alertEntryOnly; }

    /**
     * 保存・比較表示の自動復帰ボタンと説明に無操作秒数を設定する。時間管理は通常版の呼出側が行う。
     */
    void setSavedAutoReturnSeconds(const int fromSeconds) {
        this.drawState.invalidateDraw();
        this.controls.autoReturnSeconds = MathMax(0, fromSeconds);
    }

    /**
     * 手動切替後の無操作秒数を返す。
     */
    int getSavedAutoReturnSeconds() { return this.controls.autoReturnSeconds; }

    /**
     * 通常版の定期更新でのみ背景・ボタン・文字の存在確認を分散する。
     */
    void setDistributedChecks(const bool fromEnabled) {
        this.distributedChecks = fromEnabled;
        this.drawState.setDistributed(fromEnabled);
    }

    /**
     * 通常版は次の描画またはタイマーで現行世代の削除通知をまとめて照合する。
     */
    void noticePanelDeletion(const string fromName) {
        if (this.elements.objectPrefix == "" || StringFind(fromName, this.elements.objectPrefix) != 0
                || this.elements.objects == NULL || !this.elements.objects.containsName(fromName)) {
            return;
        }

        DrawWorkload::recordPanelDeleted();
        if (this.distributedChecks && this.deletions.add(fromName)) {
            return;
        }

        if (StringFind(fromName, "Background") >= 0) {
            this.drawState.invalidateLayout();
        } else {
            this.elements.objects.invalidateObject(fromName);
        }

        this.drawState.requestRetry();
    }

    /**
     * 呼び出し元の操作欄と重ならない上端を指定する。描画は次回更新時に行う。
     */
    void setTopOffset(const int fromTop) {
        this.drawState.updateOffset(this.topOffset, MathMax(12, fromTop));
    }

    /**
     * 下部の別パネルと重ならないよう、利用する高さを制限する。0は制限なし。
     */
    void setBottomReservedHeight(const int fromHeight) {
        this.drawState.updateOffset(this.bottomReservedHeight, MathMax(0, fromHeight));
    }

    /**
     * 詳細が縦に収まらない場合の右側配置の左端。0は代替配置を使用しない。
     * 右側で詳細全体が収まる場合だけ下部の予約領域を避けて全高を使う。
     */
    void setDetailFallbackLeft(const int fromLeft) {
        this.drawState.updateOffset(this.detailFallbackLeft, MathMax(0, fromLeft));
    }

    /**
     * 選択された保存時刻を返す。現在表示中は0。
     */
    datetime getSavedTime() {
        if (this.isLiveMode()) {
            return 0;
        }

        return this.dataState.savedData.savedTime;
    }

    /**
     * 保存アラートの選択IDを返す。現在値・観測データの表示中は0。
     */
    long getSavedAlertId() {
        if (this.isLiveMode()) {
            return 0;
        }

        return this.dataState.savedData.savedAlertId;
    }

    /**
     * 選択時間足を返す。
     */
    int getSelectedTimeFrame() { return this.controls.selectedTimeFrame; }

    /**
     * 現在表示中の世代に使うオブジェクト接頭辞を返す。
     */
    string getObjectPrefix() { return this.elements.objectPrefix; }

    /**
     * 全描画世代に共通する、自分の所有接頭辞を返す。
     */
    string getOwnerPrefix() { return this.prefix; }

    /**
     * 複数の更新要求を一回の描画へまとめる。
     */
    void beginDrawBatch() {
        this.drawState.beginBatch();
    }

    /**
     * 保留中の描画要求、再試行または削除通知の照合がある場合true。
     */
    bool isDrawPending() const { return this.hasDrawRequest() || this.deletions.isPending(); }

    /**
     * 描画要求または再試行がある場合true。未照合の削除通知だけでは表示を変更しない。
     */
    bool hasDrawRequest() const { return this.drawState.isPending(); }

    /**
     * 最外の更新区間で描画を反映する。削除通知だけならタイマーまで待つ。
     */
    bool endDrawBatch(const bool fromTimer = false) {
        bool requested = this.drawState.endBatch();
        if (!requested && (!fromTimer || !this.deletions.isPending())) {
            return true;
        }

        if (DrawChartActivity::deferPanel()) {
            return true;
        }

        bool succeeded = this.draw(!requested);
        DrawChartActivity::panelDrawn(succeeded && !this.isDrawPending());

        return succeeded;
    }

    /**
     * 非表示時の削除が完了した場合、または通常表示で前面への移動が不要な場合に順序を維持する。
     */
    bool canKeepFront() {
        if (!this.controls.visible) {
            return this.hiddenCleanupComplete;
        }

        return this.distributedChecks && this.elements.drawingSucceeded
            && this.elements.objects != NULL && !this.generation.needsFront();
    }

    /**
     * 後から作成されたチャート要素より手前へ、完成した次世代を配置する。
     */
    bool requestBringToFront() {
        if (!this.controls.visible) {
            return this.draw();
        }

        this.drawState.invalidateDraw();
        DrawWorkload::recordPanelFront();
        this.generation.requestFront();

        return this.draw();
    }

    /**
     * パネル内のクリックを背後のローソク足に伝えないため、表示領域内かを返す。
     */
    bool containsPoint(const int fromX, const int fromY) {
        return this.controls.visible && this.panelWidth > 0 && this.panelHeight > 0
            && fromX >= this.panelLeft && fromX < this.panelLeft + this.panelWidth
            && fromY >= this.panelTop && fromY < this.panelTop + this.panelHeight;
    }

    /**
     * 描画オブジェクトだけを消す。キャッシュと操作状態は維持する。
     */
    void clear() {
        this.deletions.clear();
        this.redrawAfterRecovery = false;
        this.drawState.invalidateLayout();
        bool cleared = this.generation.clear(this.elements, this.chartId, this.prefix);
        this.hiddenCleanupComplete = !this.controls.visible && cleared;
        this.drawState.setPending(!this.controls.visible && !cleared);
        this.panelWidth = 0;
        this.panelHeight = 0;
    }

    /**
     * 枠・操作・一覧・項目別詳細・通貨強弱を同じレイアウトで描画する。
     * @param fromDeletionOnly 削除通知の照合だけで呼ばれ、欠落がなければ描画しない場合true。
     */
    bool draw(const bool fromDeletionOnly = false) {
        if (!this.controls.visible && this.hiddenCleanupComplete) {
            return true;
        }

        this.hiddenCleanupComplete = false;
        if (this.drawState.deferDraw()) {
            return true;
        }

        if (!this.controls.visible || StringLen(this.prefix) == 0) {
            this.clear();

            return true;
        }

        DrawSyncScope syncScope(syncPanel);
        if (this.deletions.isPending() && this.deletions.checkMissing(this.chartId, this.elements.objects, this.generation)) {
            this.redrawAfterRecovery = true;
            this.drawState.invalidateDraw(true);
        } else if (fromDeletionOnly) {
            return true;
        }

        ulong buildStart = GetMicrosecondCount();
        int chartWidth = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int chartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        bool live = this.liveRefresh && !this.controls.savedMode;
        bool refreshClock = live && this.clockPending;
        this.liveRefresh = false;
        this.clockPending = false;
        if (this.canSkipDraw(chartWidth, chartHeight, live)) {
            if (refreshClock) {
                return this.drawLiveClock(chartWidth, chartHeight);
            }

            return true;
        }

        this.tableView.allowRowReuse(this.drawState.canRetainRows(chartWidth, chartHeight),
            this.distributedChecks && !this.controls.savedMode && this.drawState.canReuseLiveRows());
        this.drawState.invalidateDraw();
        ElliotPanelData data;
        this.prepareDisplayData(data);

        ElliotPanelLayout layout;
        int selectedIndex = -1;
        bool prepared = this.prepareLayout(data, layout, selectedIndex, chartWidth, chartHeight);
        DrawWorkload::recordPanelBuild(buildStart);
        if (!prepared) {
            return false;
        }

        if (!this.prepareObjects(data, layout.rowCount, layout.showTable)) {
            this.retryDraw(true);

            return false;
        }

        this.drawContents(data, layout, selectedIndex);

        return this.completeDraw();
    }

    /**
     * 自分の操作を処理し、保存の前後移動だけを呼び出し側へ返す。
     */
    ENUM_ELLIOT_PANEL_ACTION onObjectClick(const string fromName) {
        ElliotPanelClickHandler click;
        if (!this.controls.visible || !click.prepare(this.chartId, this.elements.objectPrefix, fromName)) {
            return ELLIOT_PANEL_ACTION_NONE;
        }

        ENUM_ELLIOT_PANEL_ACTION action = click.applyButton(this.controls, this.panelWidth, this.dataState.savedData,
            this.hasSavedComparison(), this.dataState.savedComparison.available, this.dataState.liveComparisonEnabled,
            this.dataState.liveComparison.available, this.widthPreference);
        if (action != ELLIOT_PANEL_ACTION_UNCHANGED) {
            this.drawState.beginClick(click.switchesComparison());
        }

        if (action != ELLIOT_PANEL_ACTION_NONE) {
            DrawWorkload::recordButtonWrites();
            if (!ObjectSetInteger(this.chartId, fromName, OBJPROP_STATE, false)) {
                this.elements.objects.invalidateObject(fromName);
                this.drawState.requestRetry();
            }
        } else {
            ElliotPanelData data = this.dataState.getDisplayData(this.controls);
            click.selectRow(this.controls, data, this.elements.objectPrefix, fromName);
            action = ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (action == ELLIOT_PANEL_ACTION_CLOSED) {
            this.clear();
        } else if (click.needsDraw()) {
            this.draw();
        }

        return action;
    }

private:
    /** チャート描画に依存しないパネルの操作状態。 */
    ElliotPanelControls controls;

    /** 通常版の定期描画で確認を分散する。 */
    bool distributedChecks;

    /** 削除通知で判明した欠落の復旧に成功するまでチャート再描画を保留する。 */
    bool redrawAfterRecovery;

    /** 非表示にしてから所有する描画世代の削除が完了した場合true。 */
    bool hiddenCleanupComplete;

    /** 現在の描画世代で各欄が共有する描画先。 */
    ElliotPanelElements elements;

    /** 波動パネルの見出しと履歴操作欄。 */
    ElliotPanelHeaderView headerView;

    /** 時間足一覧の見出し・行・ツールチップ。 */
    ElliotPanelTableView tableView;

    /** 選択した時間足の詳細欄。 */
    ElliotPanelDetailView details;

    /** 表示用コピーの注意文を組み立てる。 */
    ElliotPanelWarningBuilder warningBuilder;

    /** H1・H4の統計欄。 */
    ElliotPanelStatistics statistics;

    /** 長中期・中短期の通貨強弱欄。 */
    ElliotPanelStrengthView strengthView;

    /** チャート単位の表示幅設定。 */
    ElliotPanelWidthPreference widthPreference;

    /** 詳細欄を表示できない場合に試す右側配置の左端。0は無効。 */
    int detailFallbackLeft;

    /** チャート下部で他の操作欄に確保する高さ。 */
    int bottomReservedHeight;

    /** 他の操作欄を避ける上端位置。標準は12px。 */
    int topOffset;

    /** 描画先チャート。 */
    long chartId;

    /** このパネルだけが所有する接頭辞。 */
    string prefix;

    /** 描画予約と前回の表示寸法。 */
    ElliotPanelDrawState drawState;

    /** 同一内容の現在パネル更新。 */
    bool liveRefresh;

    /** 一括描画中に保留した分析時刻・メタデータの更新。 */
    bool clockPending;

    /** 旧表示を維持した描画世代の切替。 */
    ElliotPanelGeneration generation;

    /** 通常版で次の描画またはタイマーまで保留する削除通知。 */
    ElliotPanelDeletions deletions;

    /** 現在と保存の表示データおよび各補正情報。 */
    ElliotPanelDataState dataState;

    /** 描画したパネルの左端。 */
    int panelLeft;

    /** 描画したパネルの上端。 */
    int panelTop;

    /** 描画したパネルの幅。 */
    int panelWidth;

    /** 描画したパネルの高さ。 */
    int panelHeight;

    /**
     * 同一レイアウトの時刻更新では世代を切り替えず、既存の行と背景を保持する。
     */
    bool drawLiveClock(const int fromWidth, const int fromHeight) {
        ElliotPanelData data;
        this.prepareDisplayData(data);
        ElliotPanelLayout layout;
        int selected = -1;
        if (!this.prepareLayout(data, layout, selected, fromWidth, fromHeight)) {
            return false;
        }

        ElliotPanelHeaderLayout header;
        header.prepare(layout, false, false);
        header.reserveOptions(layout.contentLeft, this.controls);
        this.headerView.drawClock(data, layout, this.elements, header, false);
        if (!this.elements.drawingSucceeded) {
            this.retryDraw(false);

            return false;
        }

        return true;
    }

    /**
     * 通常表示で前回の描画を維持できる場合だけ省略を記録する。
     */
    bool canSkipDraw(const int fromWidth, const int fromHeight, const bool fromLiveRefresh) {
        if (!this.distributedChecks || !this.drawState.canSkip(fromWidth, fromHeight, fromLiveRefresh)) {
            return false;
        }

        DrawWorkload::recordPanelSkip();

        return true;
    }

    /**
     * 現在・保存・補正の選択を反映した表示用の複製だけに注意表示を適用する。
     */
    void prepareDisplayData(ElliotPanelData &fromData) {
        fromData = this.dataState.getDisplayData(this.controls);
        this.warningBuilder.applyWaveWarnings(fromData, this.isSavedObservationMode());
    }

    /**
     * 描画前のサイズを保持し、選択行とパネル各部の配置を決定する。
     * @return 描画に必要なサイズを確保できた場合true
     */
    bool prepareLayout(const ElliotPanelData &fromData, ElliotPanelLayout &fromLayout, int &fromSelectedIndex,
            const int chartWidth, const int chartHeight) {
        this.drawState.beginLayout(this.panelWidth, this.panelHeight, chartWidth, chartHeight);

        bool sizeAvailable = ElliotPanelLayout::preparePanel(fromLayout, fromData, this.controls,
            chartWidth, chartHeight, this.bottomReservedHeight, this.topOffset, this.detailFallbackLeft,
            fromSelectedIndex);
        this.panelLeft = fromLayout.panelLeft;
        this.panelTop = fromLayout.panelTop;
        this.panelWidth = fromLayout.panelWidth;
        if (!sizeAvailable) {
            this.clear();

            return false;
        }

        this.panelHeight = fromLayout.panelHeight;
        if (fromSelectedIndex >= 0) {
            this.controls.selectedTimeFrame = fromData.frames[fromSelectedIndex].timeFrame;
        }

        return true;
    }

    /**
     * 背景と見出しに続き、内容に応じて表または案内を描画する。
     */
    void drawContents(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout, const int fromSelectedIndex) {
        this.elements.drawingSucceeded = true;
        this.drawBackground();
        this.drawHeader(fromData, fromLayout);
        if (fromLayout.rowCount == 0 || !fromLayout.showTable) {
            this.drawMessage(fromData, fromLayout);
        } else {
            this.drawTable(fromData, fromLayout, fromSelectedIndex);
        }
    }

    /**
     * 表示領域全体の背景を描画する。
     */
    void drawBackground() {
        this.elements.drawBackground("Background", this.panelLeft, this.panelTop,
            this.panelWidth, this.panelHeight, C'25,31,41', 30);
    }

    /**
     * 現在・保存・補正の表示状態を見出しに反映する。
     */
    void drawHeader(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        this.headerView.drawHeader(fromData, fromLayout, this.elements, this.controls,
            this.dataState.liveComparisonEnabled, this.dataState.liveComparison, this.hasSavedComparison(), this.dataState.savedComparison);
    }

    /**
     * 未記録または領域不足の場合に一覧に代わるメッセージを描画する。
     */
    void drawMessage(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        string key = "Small";
        if (fromLayout.rowCount == 0) {
            key = "Empty";
        }

        this.elements.drawText(key, ElliotPanelMessage::getMessage(fromData.status, fromLayout.rowCount),
            fromLayout.contentLeft, fromLayout.getMessageTop(), fromLayout.contentWidth, 11, clrSilver);
    }

    /**
     * 波動一覧・統計・選択行の詳細と操作案内を順に描画する。
     */
    void drawTable(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout, const int fromSelectedIndex) {
        if (this.controls.savedMode) {
            this.tableView.drawTable(this.chartId, fromData, fromLayout, this.elements, this.controls.selectedTimeFrame,
                this.hasSavedComparison(), this.dataState.savedComparison, this.controls.savedCorrected);
        } else {
            this.tableView.drawTable(this.chartId, fromData, fromLayout, this.elements, this.controls.selectedTimeFrame,
                this.dataState.liveComparisonEnabled, this.dataState.liveComparison,
                ElliotPanelDisplayDataResolver::showsCorrected(this.dataState.liveComparison.available, this.controls.liveAnalysisMode));
        }

        this.statistics.draw(fromData, fromLayout, this.controls, this.elements);
        if (fromLayout.showDetails) {
            this.drawDetails(fromData, fromLayout, fromSelectedIndex);
        }

        string hint = ElliotPanelMessage::getHint(fromData.hint, fromLayout, this.controls, this.controls.autoReturnSeconds);
        this.elements.drawText("Hint", hint, fromLayout.contentLeft,
            fromLayout.hintTop, fromLayout.contentWidth, 9, clrSilver);
    }

    /**
     * 選択行の波動詳細・通貨強弱と追加指標を描画する。
     */
    void drawDetails(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout, const int fromSelectedIndex) {
        this.details.drawDetails(fromData.frames[fromSelectedIndex], fromData.digits, fromLayout, this.elements);
        this.strengthView.drawStrength(fromData.strength, fromLayout, this.elements);
        if (fromLayout.extraCount > 0) {
            this.details.drawExtras(fromData.frames[fromSelectedIndex], fromLayout, this.elements);
        }
    }

    /**
     * 背景を追加する時と前面化する時だけ、旧表示を残して次世代を準備する。
     */
    bool prepareObjects(const ElliotPanelData &fromData, const int fromRowCount, const bool fromShowTable) {
        bool replace = false;
        bool stable = false;
        if (this.elements.objects != NULL && !this.elements.objects.isEmpty()) {
            bool sameSize = this.drawState.sameSize(this.panelWidth, this.panelHeight);
            stable = sameSize && this.elements.drawingSucceeded;
            replace = this.drawState.needsReplacement(this.chartId, this.elements.objectPrefix, fromData,
                fromRowCount, fromShowTable, this.generation.needsFront(), stable,
                this.controls.statisticsExpanded, this.statistics);
            if (replace) {
                if (this.generation.needsFront()) {
                    DrawWorkload::recordCheck(panelReplaceFront);
                } else {
                    DrawWorkload::recordCheck(panelReplaceMissing);
                }
            }
        }

        if (!this.generation.begin(this.elements, this.chartId, this.prefix, replace)) {
            return false;
        }

        this.elements.objects.setStablePanel(this.distributedChecks && stable && !replace, this.drawState.isQuiet());

        return true;
    }

    /**
     * 旧世代の表示を残す場合はサイズも戻し、再描画を予約する。
     */
    void retryDraw(const bool fromRestoreSize) {
        DrawWorkload::recordPanelFail();
        DrawWorkload::recordFront(frontRetry);
        if (fromRestoreSize) {
            this.drawState.restoreSize(this.panelWidth, this.panelHeight);
        }

        this.drawState.requestRetry();
    }

    /**
     * 描画が成功した世代だけを記録し、失敗時は復旧を予約する。
     */
    bool completeDraw() {
        bool replacing = this.generation.isReplacing();
        if (!this.generation.complete(this.elements)) {
            this.retryDraw(replacing);

            return false;
        }

        if (replacing) {
            this.deletions.clear();
            DrawWorkload::recordPanelReplace();
        }

        if (this.distributedChecks) {
            this.drawState.markDrawn(this.elements.objects.hasCreatedObjects());
        }

        if (this.redrawAfterRecovery) {
            this.redrawAfterRecovery = false;
            DrawChartRedrawBatch::request(this.chartId);
        }

        return true;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_MQH
