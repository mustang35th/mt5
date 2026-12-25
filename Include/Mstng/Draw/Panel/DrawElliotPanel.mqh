//+------------------------------------------------------------------+
//|                                              DrawElliotPanel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Panel\ElliotPanelBackgroundCheck.mqh>
#include <Mstng\Draw\Panel\ElliotPanelClickHandler.mqh>
#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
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
        this.drawState.initialize();
        this.liveComparisonEnabled = false;
        this.savedComparisonEnabled = false;
        this.savedAutoReturnSeconds = 0;
        this.backgroundCheck.initialize();
        this.distributedChecks = false;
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
        this.drawState.invalidateDraw();
        this.liveData = fromData;
        if (this.controls.savedMode || !this.controls.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 最新の判定比較を値コピーする。updateLiveと同じ更新区間で呼び、描画は最後にまとめる。
     */
    void updateLiveComparison(const ElliotPanelComparisonData &fromData) {
        this.drawState.invalidateDraw();
        this.liveComparisonEnabled = true;
        this.liveComparison = fromData;
        if (!fromData.available) {
            if (this.controls.liveAnalysisMode != ELLIOT_PANEL_ANALYSIS_CURRENT) {
                this.backgroundCheck.invalidate();
                this.controls.liveAnalysisMode = ELLIOT_PANEL_ANALYSIS_CURRENT;
            }
        }
    }

    /**
     * 表示中の保存観測と一致する比較だけを使用する。
     */
    bool hasSavedComparison() {
        return this.isSavedObservationMode() && this.savedComparisonEnabled && this.savedData.allowLive
            && this.savedData.savedTime == this.savedComparison.barTime
            && this.savedData.symbolName == this.savedComparison.symbolName;
    }

    /**
     * 選択した保存観測の比較値を保持する。同時刻でもRunや保存内容が変われば元波動に戻す。
     */
    void updateSavedComparison(const ElliotPanelComparisonData &fromData, const bool fromSelectionChanged = false) {
        this.drawState.invalidateDraw();
        if (fromSelectionChanged || !this.savedComparisonEnabled || this.savedComparison.barTime != fromData.barTime
                || this.savedComparison.symbolName != fromData.symbolName || !fromData.available) {
            if (this.controls.savedCorrected) {
                this.backgroundCheck.invalidate();
                this.controls.savedCorrected = false;
            }
        }

        this.savedComparison = fromData;
        this.savedComparisonEnabled = true;
        // 観測本体が同じでも、補正の再照合だけで切替可否や表示内容が変わる。
        if (this.controls.savedMode && this.controls.visible) {
            this.drawState.setPending(true);
        }
    }

    /**
     * 保存キャッシュだけを更新し、開閉・展開・表示モードを維持する。
     */
    bool updateSaved(const ElliotPanelData &fromData) {
        this.drawState.invalidateDraw();
        this.savedData = fromData;
        if (this.isLiveMode() || !this.controls.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 保存値へ切り替える。初回だけ詳細を展開し、前後移動では展開状態を保つ。
     */
    bool showSaved(const ElliotPanelData &fromData) {
        this.drawState.invalidateDraw();
        this.backgroundCheck.invalidate();
        this.controls.showSaved(fromData);
        this.savedComparisonEnabled = false;
        this.savedData = fromData;

        return this.draw();
    }

    /**
     * 最新のキャッシュへ戻り、選択時間足と展開状態を維持する。
     */
    bool showLive() {
        this.drawState.invalidateDraw();
        this.backgroundCheck.invalidate();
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
        this.drawState.invalidateDraw();
        this.backgroundCheck.invalidate();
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
     * 保存表示または現在パネルの「元」「補正後」を選択中の場合true。
     */
    bool isAutoReturnTarget() {
        return this.isSavedMode() || this.controls.liveAnalysisMode != ELLIOT_PANEL_ANALYSIS_CURRENT;
    }

    /**
     * 保存観測を選択中の場合true。現在値でもアラートIDは0になるためモードも確認する。
     */
    bool isSavedObservationMode() { return this.isSavedMode() && this.savedData.savedAlertId == 0; }

    /**
     * DBアラートを選択中の場合true。
     */
    bool isSavedAlertMode() { return this.isSavedMode() && this.savedData.savedAlertId > 0; }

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
        return this.liveData.rowCount > 0 && (this.isLiveMode() || this.savedData.allowLive);
    }

    /**
     * 保存・比較表示の説明へ無操作秒数を付ける。時間管理は通常版の呼出側が行う。
     */
    void setSavedAutoReturnSeconds(const int fromSeconds) {
        this.drawState.invalidateDraw();
        this.savedAutoReturnSeconds = MathMax(0, fromSeconds);
    }

    /**
     * 通常版の定期更新でのみ背景・ボタン・文字の存在確認を分散する。
     */
    void setDistributedChecks(const bool fromEnabled) {
        this.drawState.invalidateDraw();
        this.distributedChecks = fromEnabled;
        this.backgroundCheck.setDistributed(fromEnabled);
    }

    /**
     * 現行世代の背景は表示順を含めて再確認し、文字とボタンは削除された名前だけを復旧する。
     */
    void noticePanelDeletion(const string fromName) {
        if (this.elements.objectPrefix == "" || StringFind(fromName, this.elements.objectPrefix) != 0
                || this.elements.objects == NULL || !this.elements.objects.containsName(fromName)) {
            return;
        }

        this.drawState.invalidateDraw();
        if (StringFind(fromName, "Background") >= 0) {
            this.backgroundCheck.invalidate();
        } else {
            this.elements.objects.invalidateObject(fromName);
        }

        this.drawState.setPending(true);
    }

    /**
     * 呼び出し元の操作欄と重ならない上端を指定する。描画は次回更新時に行う。
     */
    void setTopOffset(const int fromTop) {
        int value = MathMax(12, fromTop);
        if (this.topOffset != value) {
            this.drawState.invalidateDraw();
            this.topOffset = value;
        }
    }

    /**
     * 下部の別パネルと重ならないよう、利用する高さを制限する。0は制限なし。
     */
    void setBottomReservedHeight(const int fromHeight) {
        int value = MathMax(0, fromHeight);
        if (this.bottomReservedHeight != value) {
            this.drawState.invalidateDraw();
            this.bottomReservedHeight = value;
        }
    }

    /**
     * 詳細が縦に収まらない場合の右側配置の左端。0は代替配置を使用しない。
     * 右側で詳細全体が収まる場合だけ下部の予約領域を避けて全高を使う。
     */
    void setDetailFallbackLeft(const int fromLeft) {
        int value = MathMax(0, fromLeft);
        if (this.detailFallbackLeft != value) {
            this.drawState.invalidateDraw();
            this.detailFallbackLeft = value;
        }
    }

    /**
     * 選択された保存時刻を返す。現在表示中は0。
     */
    datetime getSavedTime() {
        if (this.isLiveMode()) {
            return 0;
        }

        return this.savedData.savedTime;
    }

    /**
     * 保存アラートの選択IDを返す。現在値・観測データの表示中は0。
     */
    long getSavedAlertId() {
        if (this.isLiveMode()) {
            return 0;
        }

        return this.savedData.savedAlertId;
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
     * 保留中の描画要求または前回失敗した描画の再試行がある場合true。
     */
    bool isDrawPending() const { return this.drawState.isPending(); }

    /**
     * 最外の更新区間を抜けた時だけ保留した描画を反映する。
     */
    bool endDrawBatch() {
        if (this.drawState.endBatch()) {
            return this.draw();
        }

        return true;
    }

    /**
     * 後から作成されたチャート要素より手前へ、完成した次世代を配置する。
     */
    bool requestBringToFront() {
        this.drawState.invalidateDraw();
        this.generation.requestFront();

        return this.draw();
    }

    /**
     * パネルの背後にある目印のホバーを抑止する。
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
        this.drawState.invalidateDraw();
        this.backgroundCheck.invalidate();
        this.generation.clear(this.elements, this.chartId, this.prefix);
        this.drawState.setPending(false);
        this.panelWidth = 0;
        this.panelHeight = 0;
    }

    /**
     * 枠・操作・一覧・項目別詳細・通貨強弱を同じレイアウトで描画する。
     */
    bool draw() {
        if (this.drawState.deferDraw()) {
            return true;
        }

        if (!this.controls.visible || StringLen(this.prefix) == 0) {
            this.clear();

            return true;
        }

        DrawSyncScope syncScope(syncPanel);
        ulong buildStart = GetMicrosecondCount();
        int chartWidth = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int chartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (this.distributedChecks && this.drawState.canSkip(chartWidth, chartHeight)) {
            DrawWorkload::recordPanelSkip();

            return true;
        }

        this.drawState.invalidateDraw();
        ElliotPanelData data = this.getDisplayData();
        this.warningBuilder.applyWaveWarnings(data, this.isSavedObservationMode());

        ElliotPanelLayout layout;
        int selectedIndex = -1;
        bool prepared = this.prepareLayout(data, layout, selectedIndex, chartWidth, chartHeight);
        DrawWorkload::recordPanelBuild(buildStart);
        if (!prepared) {
            return false;
        }

        if (!this.prepareObjects(data, layout.rowCount, layout.showTable)) {
            this.drawState.restoreSize(this.panelWidth, this.panelHeight);
            this.drawState.setPending(true);

            return false;
        }

        this.elements.drawingSucceeded = true;
        this.drawBackground();
        this.drawHeader(data, layout);
        if (layout.rowCount == 0 || !layout.showTable) {
            this.drawMessage(data, layout);
        } else {
            this.drawTable(data, layout, selectedIndex);
        }

        bool success = this.completeDraw();
        if (success && this.distributedChecks) {
            this.drawState.markDrawn();
        }

        return success;
    }

    /**
     * 自分の操作を処理し、保存の前後移動だけを呼び出し側へ返す。
     */
    ENUM_ELLIOT_PANEL_ACTION onObjectClick(const string fromName) {
        ElliotPanelClickHandler click;
        if (!this.controls.visible || !click.prepare(this.chartId, this.elements.objectPrefix, fromName)) {
            return ELLIOT_PANEL_ACTION_NONE;
        }

        this.drawState.invalidateDraw();
        this.backgroundCheck.invalidate();
        ENUM_ELLIOT_PANEL_ACTION action = click.applyButton(this.controls, this.panelWidth, this.savedData,
            this.hasSavedComparison(), this.savedComparison.available, this.liveComparisonEnabled,
            this.liveComparison.available, this.widthPreference);
        if (action != ELLIOT_PANEL_ACTION_NONE) {
            DrawWorkload::recordButtonWrites();
            if (!ObjectSetInteger(this.chartId, fromName, OBJPROP_STATE, false)) {
                this.elements.objects.invalidateObject(fromName);
                this.drawState.setPending(true);
            }
        } else {
            ElliotPanelData data = this.getDisplayData();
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

    /** 通常版だけが指定する自動復帰説明の秒数。0は説明なし。 */
    int savedAutoReturnSeconds;

    /** 背景の存在確認と時間足行の巡回状態。 */
    ElliotPanelBackgroundCheck backgroundCheck;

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

    /** 旧表示を維持した描画世代の切替。 */
    ElliotPanelGeneration generation;

    /** 最新の分析結果の表示用キャッシュ。 */
    ElliotPanelData liveData;

    /** 同じ判定時点の元・補正後。描画専用で分析参照を持たない。 */
    ElliotPanelComparisonData liveComparison;

    /** 選択した保存観測の補正前後。現在判定の比較とは混在させない。 */
    ElliotPanelComparisonData savedComparison;

    /** 保存観測の補正状態を取得済みの場合true。記録なしも含む。 */
    bool savedComparisonEnabled;

    /** 通常版の現在パネルで比較操作を表示する場合true。 */
    bool liveComparisonEnabled;

    /** 選択した保存時刻の表示用キャッシュ。 */
    ElliotPanelData savedData;

    /** 描画したパネルの左端。 */
    int panelLeft;

    /** 描画したパネルの上端。 */
    int panelTop;

    /** 描画したパネルの幅。 */
    int panelWidth;

    /** 描画したパネルの高さ。 */
    int panelHeight;

    /**
     * 描画前のサイズを保持し、選択行とパネル各部の配置を決定する。
     * @return 描画に必要なサイズを確保できた場合true
     */
    bool prepareLayout(const ElliotPanelData &fromData, ElliotPanelLayout &fromLayout, int &fromSelectedIndex,
            const int chartWidth, const int chartHeight) {
        if (this.drawState.beginLayout(this.panelWidth, this.panelHeight, chartWidth, chartHeight)) {
            this.backgroundCheck.invalidate();
        }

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
            this.liveComparisonEnabled, this.liveComparison, this.hasSavedComparison(), this.savedComparison);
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
        this.tableView.drawTable(this.chartId, fromData, fromLayout, this.elements, this.controls.selectedTimeFrame,
            this.hasSavedComparison(), this.savedComparison);
        this.statistics.draw(fromData, fromLayout, this.controls, this.elements);
        if (fromLayout.showDetails) {
            this.drawDetails(fromData, fromLayout, fromSelectedIndex);
        }

        string hint = ElliotPanelMessage::getHint(fromData.hint, fromLayout, this.controls, this.savedAutoReturnSeconds);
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
            replace = this.backgroundCheck.needsReplacement(this.chartId, this.elements.objectPrefix, fromData,
                fromRowCount, fromShowTable, this.generation.needsFront(), stable,
                this.controls.statisticsExpanded, this.statistics);
        }

        if (!this.generation.begin(this.elements, this.chartId, this.prefix, replace)) {
            return false;
        }

        this.elements.objects.setStablePanel(this.distributedChecks && stable && !replace);

        return true;
    }

    /**
     * 世代切替に失敗した場合は旧表示のサイズに戻し、再描画を予約する。
     */
    bool completeDraw() {
        bool replacing = this.generation.isReplacing();
        bool success = this.generation.complete(this.elements);
        if (!success) {
            if (replacing) {
                this.drawState.restoreSize(this.panelWidth, this.panelHeight);
            }

            this.drawState.setPending(true);
        }

        return success;
    }

    /**
     * 保存・判定時比較・最新の一枚を選ぶ。異なる時点の行や値幅を組み合わせない。
     */
    ElliotPanelData getDisplayData() {
        if (this.controls.savedMode) {
            return ElliotPanelDisplayDataResolver::resolveSaved(this.savedData, this.savedComparison,
                this.hasSavedComparison(), this.controls.savedCorrected);
        }

        return ElliotPanelDisplayDataResolver::resolveLive(this.liveData, this.liveComparison,
            this.controls.liveAnalysisMode);
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_MQH
