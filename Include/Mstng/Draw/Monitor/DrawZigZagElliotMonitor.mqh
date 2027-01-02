//+------------------------------------------------------------------+
//|                                      DrawZigZagElliotMonitor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_MONITOR_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_MONITOR_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorCells.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorHeader.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorObjectRegistry.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorSummary.mqh>
#include <Mstng\Draw\Monitor\MonitorDisplayOrder.mqh>
#include <Mstng\Draw\Monitor\MonitorEntryFormatter.mqh>
#include <Mstng\Draw\Monitor\MonitorRowStyle.mqh>
#include <Mstng\Draw\Monitor\MonitorRowUpdateState.mqh>
#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorTarget.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 選択した対象通貨の監視足の判定とチャート表示状況を、独立した固定パネルに表示する。
 * 現在の判定と保持された直近成立時刻を区別し、描画変更だけを呼び出し元へ通知する。
 */
class DrawZigZagElliotMonitor {
public:
    /**
     * 未初期化状態で作成する。
     */
    DrawZigZagElliotMonitor() {
        this.chartId = 0;
        this.objectPrefix = "";
        this.initialized = false;
        this.registry.changed = false;
        this.previousRowCount = 0;
        this.rowUpdates.reset();
        this.layout.layoutInputKey = "";
        this.registry.rowDrawFailed = false;
        this.mouseMoveOwned = false;
    }

    /**
     * 自身が所有する描画オブジェクトを解放する。
     */
    ~DrawZigZagElliotMonitor() {
        this.destroy();
    }

    /**
     * 描画先とインスタンス固有の接頭辞を指定する。
     *
     * @param fromChartId 描画対象チャート。0は現在のチャート。
     * @param fromPrefix 他の描画と重複しない40文字以内の接頭辞。
     * @param fromFontSize 一覧の基準フォントサイズ。
     * @param fromTerminalDisplayName 監視パネルに表示する端末名。空欄なら省略する。
     * @return パネルを作成できた場合true。
     */
    bool initialize(const long fromChartId, const string fromPrefix, const int fromFontSize,
            const string fromTerminalDisplayName = "") {
        if (fromPrefix == "" || StringLen(fromPrefix) > 40 || fromChartId < 0) {
            return false;
        }

        this.destroy();
        this.chartId = fromChartId;
        this.objectPrefix = fromPrefix;
        this.registry.initialize(fromChartId, fromPrefix);
        this.header.initialize(this.registry, this.layout, fromChartId, fromPrefix, fromFontSize, fromTerminalDisplayName);
        this.initialized = true;
        if (!this.enableMouseMove() || !this.registry.ensurePanel()) {
            this.destroy();

            return false;
        }

        return true;
    }

    /**
     * 選択された表示順へ索引だけを並べ替え、変更した項目だけを反映する。
     *
     * @param fromStates 監視対象の状態一覧。元の並びは変更しない。
     * @param fromMonitoring 監視が有効な場合true。
     * @param fromAutoOpen 自動チャート表示が有効な場合true。
     * @param fromOpenCount 監視機能が現在保持しているチャート枚数。
     * @param fromMaxOpenCharts チャート表示枚数の上限。
     * @param fromLastEvaluationTime 最後に判定・データ確認を試みたサーバー時刻。
     * @param fromProgress 共通の対象足に対する進捗と確認処理の状況。
     * @param fromTargetMode コントローラーが監視している通貨ペア範囲。
     * @param fromForceRows 全可視行を更新する場合true。通常の巡回では変更行だけ更新する。
     * @return 描画オブジェクトを変更した場合true。
     */
    bool update(CArrayObj &fromStates, const bool fromMonitoring, const bool fromAutoOpen,
            const int fromOpenCount, const int fromMaxOpenCharts, const datetime fromLastEvaluationTime,
            const ZigZagElliotMonitorProgress &fromProgress,
            const ENUM_ZIGZAG_MONITOR_TARGET fromTargetMode = ZIGZAG_MONITOR_TARGET_GMO,
            const bool fromForceRows = true) {
        if (!this.initialized) {
            return false;
        }

        this.registry.changed = false;
        this.header.targetMode = fromTargetMode;
        bool orderChanged = this.order.refresh(fromStates, this.header.sortOrder,
            fromProgress.targetBarTime, fromForceRows);
        this.header.prepareLayout(this.order.stateCount);
        this.header.drawPanelHeader(this.order.stateCount, fromMonitoring, fromAutoOpen);
        if (fromForceRows || this.retryHiddenButtons || this.previousRowCount != this.layout.visibleRowCount
                || (orderChanged && this.layout.visibleRowCount < this.order.stateCount)) {
            this.retryHiddenButtons = !this.removeHiddenChartButtons(fromStates, this.order.indexes);
        }

        this.cells.configure(this.registry, this.layout, this.objectPrefix, this.header.detailView);
        this.drawChangedRows(fromStates, this.order.indexes, fromProgress, fromForceRows);

        for (int i = this.layout.visibleRowCount; i < this.previousRowCount; i++) {
            this.cells.removeRow(i);
        }

        this.previousRowCount = this.layout.visibleRowCount;
        DrawMonitorSummary::draw(this.registry, this.layout, this.objectPrefix, this.order.stateCount,
            this.order.confirmedCount, this.order.entryCount, fromMonitoring, fromOpenCount, fromMaxOpenCharts,
            fromLastEvaluationTime, fromProgress);
        this.header.drawSortControls();

        return this.registry.changed;
    }

    /**
     * 結果を上書きする前に、表示順や保持件数に影響する変更を検出する。
     */
    void beforeResultUpdate(const ZigZagElliotMonitorSymbolState &fromState,
            const ZigZagElliotMonitorResult &fromResult) {
        this.order.beforeResultUpdate(this.header.sortOrder, fromState, fromResult);
    }

    /**
     * 標準コンボの通知を先に処理し、背面操作とソート変更を分けて呼び出し元へ返す。
     *
     * @param fromSortChanged 表示順を更新する必要がある場合true。
     * @return このパネルのソート操作として消費した場合true。
     */
    bool handleSortControlEvent(const int fromEventId, const long &fromLongParam,
            const double &fromDoubleParam, const string &fromStringParam, bool &fromSortChanged) {
        bool targetChanged = false;
        ENUM_ZIGZAG_MONITOR_TARGET selectedTarget = this.header.targetMode;

        return this.handleControlEvent(fromEventId, fromLongParam, fromDoubleParam,
            fromStringParam, fromSortChanged, targetChanged, selectedTarget);
    }

    /**
     * 展開中のコンボへ優先配送し、監視対象と並び順の変更を別々に通知する。
     *
     * @return コンボまたはソート操作として消費した場合true。
     */
    bool handleControlEvent(const int fromEventId, const long &fromLongParam,
            const double &fromDoubleParam, const string &fromStringParam, bool &fromSortChanged,
            bool &fromTargetChanged, ENUM_ZIGZAG_MONITOR_TARGET &fromSelectedTarget) {
        return this.header.handleControlEvent(fromEventId, fromLongParam, fromDoubleParam, fromStringParam,
            fromSortChanged, fromTargetChanged, fromSelectedTarget);
    }

    /**
     * 自身のソート見出しとENTRY優先ボタンの押下を受け付ける。
     * 表示更新は呼び出し元に任せ、監視対象の並びは変更しない。
     *
     * @param fromObjectName クリックされたオブジェクト名。
     * @return ソート設定を切り替えた場合true。
     */
    bool handleSortClick(const string fromObjectName) {
        return this.header.handleSortClick(fromObjectName);
    }

    /**
     * 表示切替だけを処理し、判定内訳で使用しない方向列を取り除く。
     */
    bool handleViewClick(const string fromObjectName) {
        return this.header.handleViewClick(fromObjectName, this.previousRowCount);
    }

    /**
     * 監視切り替えボタンのオブジェクト名を取得する。
     */
    string getMonitorButtonName() { return this.objectPrefix + "MonitorButton"; }

    /**
     * 自動表示切り替えボタンのオブジェクト名を取得する。
     */
    string getAutoButtonName() { return this.objectPrefix + "AutoButton"; }

    /**
     * 並び順に依存しない通貨別の手動チャート表示ボタン名を取得する。
     *
     * @param fromCanonicalSymbolName 正規通貨ペア名。
     * @return インスタンスと通貨を特定するオブジェクト名。
     */
    string getChartButtonName(const string fromCanonicalSymbolName) {
        return this.objectPrefix + "Open" + fromCanonicalSymbolName;
    }

    /**
     * 自身の固有接頭辞に一致するオブジェクトだけを削除する。
     */
    void destroy() {
        this.header.destroy();
        if (this.mouseMoveOwned) {
            ChartSetInteger(this.chartId, CHART_EVENT_MOUSE_MOVE, false);
            this.mouseMoveOwned = false;
        }

        this.registry.clear(this.initialized);
        this.order.invalidate();
        this.retryHiddenButtons = false;
        this.rowUpdates.reset();
        this.layout.layoutInputKey = "";
        this.previousRowCount = 0;
        this.initialized = false;
        this.objectPrefix = "";
    }

private:
    /** 監視一覧の描画要素と差分設定。 */
    DrawMonitorObjectRegistry registry;

    /** 通常表示と詳細表示のセル描画。 */
    DrawMonitorCells cells;

    /** 描画先チャートID。 */
    long chartId;

    /** 他の描画と共有しないオブジェクト名接頭辞。 */
    string objectPrefix;

    /** initializeに成功している場合true。 */
    bool initialized;

    /** GMO対象の印を付けるための共通定義。 */
    ZigZagElliotMonitorTarget targetSelector;

    /** 見出しと表示操作。 */
    DrawMonitorHeader header;

    /** 2つの標準コンボに必要なマウス通知を自身が有効にした場合true。 */
    bool mouseMoveOwned;

    /** 前回描画した行数。 */
    int previousRowCount;

    /** 一覧の行ごとの再描画判定。 */
    MonitorRowUpdateState rowUpdates;

    /** 直前に集計した表示順。監視側のオブジェクトは保持しない。 */
    MonitorDisplayOrder order;

    /** 非表示ボタンの削除に失敗した場合は次の描画でも照合する。 */
    bool retryHiddenButtons;

    /** 一覧のレイアウトと前回計算時の入力。 */
    ZigZagElliotMonitorLayout layout;

    /**
     * 2つの標準コンボが共用するマウス通知を、作成時に一度だけ確保する。
     */
    bool enableMouseMove() {
        long mouseMoveEnabled = 0;
        if (!ChartGetInteger(this.chartId, CHART_EVENT_MOUSE_MOVE, 0, mouseMoveEnabled)) {
            return false;
        }

        if (mouseMoveEnabled == 0) {
            if (!ChartSetInteger(this.chartId, CHART_EVENT_MOUSE_MOVE, true)) {
                return false;
            }

            this.mouseMoveOwned = true;
        }

        return true;
    }

    /**
     * 値変更・行移動・確認中の切替があった可視行だけ描画する。
     * 新しい監視足・レイアウト変更時は全行を更新し、失敗行は次回再試行する。
     */
    void drawChangedRows(CArrayObj &fromStates, int &fromIndexes[],
            const ZigZagElliotMonitorProgress &fromProgress, const bool fromForceRows) {
        this.rowUpdates.begin(this.layout, this.header.detailView, fromProgress.targetBarTime, fromForceRows);
        for (int i = 0; i < this.layout.visibleRowCount; i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(fromIndexes[i]);
            if (state == NULL) {
                continue;
            }

            bool active = fromProgress.isActive(state.canonicalSymbolName, state.symbolName);
            if (!this.rowUpdates.needsDraw(i, state.canonicalSymbolName, active, state.displayDirty)) {
                continue;
            }

            this.registry.rowDrawFailed = false;
            this.drawRow(i, state, fromProgress);
            state.displayDirty = this.registry.rowDrawFailed;
            this.rowUpdates.remember(i, state.canonicalSymbolName, active);
        }
    }

    /**
     * 確認理由と前回の結果を区別し、直近成立時刻とチャート状態を独立した列へ表示する。
     */
    void drawRow(const int fromRowIndex, ZigZagElliotMonitorSymbolState *fromState,
            const ZigZagElliotMonitorProgress &fromProgress) {
        if (fromState == NULL) {
            return;
        }

        string rowPrefix = "Row" + IntegerToString(fromRowIndex);
        int rowTop = this.layout.rowsTop + fromRowIndex * this.layout.rowHeight;
        MonitorRowStyle style;
        style.resolve(fromRowIndex, fromState, fromProgress, this.header.detailView);

        string symbolText = fromState.canonicalSymbolName;
        if (this.isGmo(fromState.canonicalSymbolName)) {
            symbolText += " [G]";
        }

        string tooltip = MonitorEntryFormatter::buildTooltip(fromState, fromProgress, this.header.detailView);
        bool fresh = !style.active && fromProgress.targetBarTime > 0 && fromState.result.barTime == fromProgress.targetBarTime;
        if (this.header.detailView && fresh && fromState.result.details.judgeStep > MTF3IN3_JUDGE_WAVE) {
            string waveReason = ZigZagElliotEntryText::waveRule(_Period);
            style.statusText += " / " + waveReason;
            tooltip = waveReason + "\n" + tooltip;
        }

        this.registry.drawRectangle(rowPrefix + "Background", this.layout.panelLeft + 1, rowTop - 1,
            (int)MathMax(1, this.layout.panelWidth - 2), this.layout.rowHeight, style.rowColor, style.rowColor);
        this.registry.drawLabel(rowPrefix + "No", this.layout.contentLeft, rowTop + 2, this.layout.rowNumberWidth - 5,
            this.layout.bodyFontSize, C'158,170,185', IntegerToString(fromRowIndex + 1), tooltip);
        this.registry.drawLabel(rowPrefix + "Column0", this.layout.columnLeft[0], rowTop + 2,
            this.layout.columnWidth[0] - 5, this.layout.bodyFontSize, clrWhiteSmoke, symbolText, tooltip);
        this.registry.drawLabel(rowPrefix + "Column1", this.layout.columnLeft[1], rowTop + 2,
            this.layout.columnWidth[1] - 5, this.layout.bodyFontSize, style.statusColor, style.statusText, tooltip);
        this.cells.draw(rowPrefix, rowTop + 2, fromState, style.active, fresh, fromProgress.targetBarTime, tooltip);
        this.registry.drawButton("Open" + fromState.canonicalSymbolName, this.layout.columnLeft[7], rowTop + 1,
            (int)MathMax(1, this.layout.columnWidth[7] - 5), "表示", C'42,75,116',
            fromState.canonicalSymbolName + "の" + MonitorFrame::label() + "チャートを表示して前面へ移動します。"
                + "\nエントリー成立・監視・自動表示のON/OFFに関係なく操作できます。",
            this.layout.rowHeight - 3, this.layout.bodyFontSize);
    }

    /**
     * 共通定義のGMO対象だけに印を付ける。
     */
    bool isGmo(const string fromSymbolName) {
        return this.targetSelector.isSelected(fromSymbolName, ZIGZAG_MONITOR_TARGET_GMO);
    }

    /**
     * 表示範囲から外れた通貨の手動ボタンを削除し、再表示できる状態へ戻す。
     * 行番号では判定せず、並び替え後も表示中の同じ通貨のボタンを維持する。
     */
    bool removeHiddenChartButtons(CArrayObj &fromStates, const int &fromIndexes[]) {
        string visibleNames[];
        int count = this.layout.visibleRowCount;
        if (ArrayResize(visibleNames, count) != count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(fromIndexes[i]);
            if (state != NULL) {
                visibleNames[i] = this.getChartButtonName(state.canonicalSymbolName);
            }
        }

        return this.registry.removeHiddenButtons(visibleNames);
    }

};

#endif // MSTNG_DRAW_ZIGZAG_ELLIOT_MONITOR_MQH
