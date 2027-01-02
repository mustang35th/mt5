//+------------------------------------------------------------------+
//|                                            DrawMonitorHeader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_HEADER_MQH
#define MSTNG_DRAW_MONITOR_HEADER_MQH

#include <Mstng\Draw\Monitor\DrawMonitorColumnHeader.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorObjectRegistry.mqh>
#include <Mstng\Draw\Monitor\DrawZigZagElliotMonitorSortCombo.mqh>
#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorTarget.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorSort.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 監視一覧の見出し、並び順と監視対象のコンボ、表示切替を管理する。
 * 展開中のコンボを優先して、背面のボタンへのイベント伝播を抑える。
 */
class DrawMonitorHeader {
public:
    /** 画面更新と監視切替をまたいで保持する表示順。 */
    ZigZagElliotMonitorSort sortOrder;

    /** 最後に描画した監視対象。 */
    ENUM_ZIGZAG_MONITOR_TARGET targetMode;

    /** 判定で使った値を1行に表示する場合true。 */
    bool detailView;

    /**
     * 初期化前のイベントでも既定の監視対象を返せるようにする。
     */
    DrawMonitorHeader() {
        this.initialized = false;
        this.targetMode = ZIGZAG_MONITOR_TARGET_GMO;
        this.detailView = false;
        this.sortOrder.reset();
    }

    /**
     * 一覧が所有する描画先とレイアウトを参照し、タイトルと並び順を初期化する。
     */
    void initialize(DrawMonitorObjectRegistry &fromRegistry, ZigZagElliotMonitorLayout &fromLayout,
            const long fromChartId, const string fromPrefix, const int fromFontSize,
            const string fromTerminalDisplayName) {
        this.registry = GetPointer(fromRegistry);
        this.layout = GetPointer(fromLayout);
        this.chartId = fromChartId;
        this.objectPrefix = fromPrefix;
        this.headerKey = "";
        this.titlePrefix = fromTerminalDisplayName;
        StringTrimLeft(this.titlePrefix);
        StringTrimRight(this.titlePrefix);
        if (this.titlePrefix != "") {
            this.titlePrefix = "【" + this.titlePrefix + "】 ";
        }

        this.requestedFontSize = (int)MathMax(6, MathMin(16, fromFontSize));
        this.sortOrder.reset();
        this.targetMode = ZIGZAG_MONITOR_TARGET_GMO;
        this.initialized = true;
        this.detailView = false;
    }

    /**
     * 展開中のコンボへ優先配送し、監視対象と並び順の変更を別々に通知する。
     *
     * @return コンボまたはソート操作として消費した場合true。
     */
    bool handleControlEvent(const int fromEventId, const long &fromLongParam,
            const double &fromDoubleParam, const string &fromStringParam, bool &fromSortChanged,
            bool &fromTargetChanged, ENUM_ZIGZAG_MONITOR_TARGET &fromSelectedTarget) {
        fromSortChanged = false;
        fromTargetChanged = false;
        fromSelectedTarget = this.targetMode;
        if (!this.initialized) {
            return false;
        }

        bool sortSelectionChanged = false;
        bool targetSelectionChanged = false;
        bool sortHandled = false;
        bool targetHandled = false;
        int selectedColumn = this.sortOrder.getColumnIndex();
        int selectedTarget = (int)this.targetMode;
        if (this.targetCombo.isPopupOpen()) {
            targetHandled = this.targetCombo.handleEvent(fromEventId, fromLongParam, fromDoubleParam,
                fromStringParam, targetSelectionChanged, selectedTarget);
            if (targetHandled) {
                this.sortCombo.blockEvent(fromEventId, fromLongParam, fromDoubleParam, fromStringParam);
            } else {
                sortHandled = this.sortCombo.handleEvent(fromEventId, fromLongParam, fromDoubleParam,
                    fromStringParam, sortSelectionChanged, selectedColumn);
            }
        } else {
            sortHandled = this.sortCombo.handleEvent(fromEventId, fromLongParam, fromDoubleParam,
                fromStringParam, sortSelectionChanged, selectedColumn);
            if (sortHandled) {
                this.targetCombo.blockEvent(fromEventId, fromLongParam, fromDoubleParam, fromStringParam);
            } else {
                targetHandled = this.targetCombo.handleEvent(fromEventId, fromLongParam, fromDoubleParam,
                    fromStringParam, targetSelectionChanged, selectedTarget);
            }
        }

        if (sortHandled && this.sortCombo.isPopupOpen()) {
            this.targetCombo.closePopup();
        } else if (targetHandled && this.targetCombo.isPopupOpen()) {
            this.sortCombo.closePopup();
        }

        if (sortSelectionChanged && selectedColumn != this.sortOrder.getColumnIndex()) {
            fromSortChanged = this.sortOrder.setColumn(selectedColumn);
        }

        ENUM_ZIGZAG_MONITOR_TARGET selectedMode = (ENUM_ZIGZAG_MONITOR_TARGET)selectedTarget;
        if (targetSelectionChanged && ZigZagElliotMonitorTarget::isValid(selectedMode)
                && selectedMode != this.targetMode) {
            fromSelectedTarget = selectedMode;
            fromTargetChanged = true;
        }

        if (sortHandled || targetHandled) {
            return true;
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK) {
            fromSortChanged = this.handleSortClick(fromStringParam);

            return fromSortChanged;
        }

        return false;
    }

    /**
     * 自身のソート見出しとENTRY優先ボタンの押下を受け付ける。
     * 表示更新は呼び出し元に任せ、監視対象の並びは変更しない。
     *
     * @param fromObjectName クリックされたオブジェクト名。
     * @return ソート設定を切り替えた場合true。
     */
    bool handleSortClick(const string fromObjectName) {
        if (!this.initialized) {
            return false;
        }

        if (fromObjectName == this.objectPrefix + "EntryPriorityButton") {
            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            this.sortOrder.toggleEntryPriority();

            return true;
        }

        if (fromObjectName == this.objectPrefix + "SortDirectionButton") {
            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            this.sortOrder.toggleDirection();

            return true;
        }

        for (int i = 0; i < 8; i++) {
            if (fromObjectName != this.objectPrefix + "SortHeader" + IntegerToString(i)) {
                continue;
            }

            if (!this.sortOrder.selectColumn(i)) {
                return false;
            }

            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);

            return true;
        }

        return false;
    }

    /**
     * 表示切替だけを処理し、判定内訳で使用しない方向列を取り除く。
     */
    bool handleViewClick(const string fromObjectName, const int fromPreviousRowCount) {
        if (!this.initialized || fromObjectName != this.objectPrefix + "ViewButton") {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
        this.detailView = !this.detailView;
        this.headerKey = "";
        if (this.detailView) {
            for (int i = 11; i < 14; i++) {
                this.registry.removeObject(this.objectPrefix + "Header" + IntegerToString(i));
                for (int j = 0; j < fromPreviousRowCount; j++) {
                    this.registry.removeObject(this.objectPrefix + "Row" + IntegerToString(j) + "Column" + IntegerToString(i));
                }
            }
        }

        return true;
    }

    /**
     * 配置を再計算したときは見出しも更新する。
     */
    void prepareLayout(const int fromStateCount) {
        if (this.layout.updateLayout(this.chartId, fromStateCount, this.requestedFontSize, this.detailView)) {
            this.headerKey = "";
        }
    }

    /**
     * 配置・表示設定が変わった場合だけ背景・タイトル・操作ボタン・列見出しを更新する。
     * 計測・描画に失敗した場合はキーを確定せず、次回に再試行する。
     */
    void drawPanelHeader(const int fromStateCount, const bool fromMonitoring, const bool fromAutoOpen) {
        string key = this.layout.layoutInputKey + StringFormat("|%d|%d|%d|%d|%d|%d",
            (int)this.targetMode, (int)fromMonitoring, (int)fromAutoOpen,
            this.sortOrder.getColumnIndex(), (int)this.sortOrder.isAscending(),
            (int)this.sortOrder.isEntryPriority());
        if (this.headerKey == key) {
            return;
        }

        bool previousFailure = this.registry.rowDrawFailed;
        this.registry.rowDrawFailed = false;
        this.registry.drawRectangle("Panel", this.layout.panelLeft, this.layout.panelTop, this.layout.panelWidth,
            this.layout.panelHeight, C'12,15,20', C'65,74,88');

        this.drawToolbar(fromStateCount, fromMonitoring, fromAutoOpen);
        this.drawColumnHeaders();

        if (!this.registry.rowDrawFailed && this.layout.layoutInputKey != "") {
            this.headerKey = key;
        } else {
            this.headerKey = "";
        }

        this.registry.rowDrawFailed = previousFailure || this.registry.rowDrawFailed;
    }

    /**
     * 表の描画後に標準コンボを配置し、展開したリストを既存ラベルより前へ出す。
     */
    void drawSortControls() {
        int gap = (int)MathMin(8, this.layout.contentWidth / 40);
        int targetLabelWidth = (int)MathMin(this.layout.bodyFontSize * 8, this.layout.contentWidth / 4);
        int targetComboWidth = (int)MathMax(0, MathMin(180, this.layout.contentWidth - targetLabelWidth - gap));
        int targetComboLeft = this.layout.contentLeft + targetLabelWidth + gap;
        int sortLeft = this.layout.contentLeft;
        int sortWidth = this.layout.contentWidth;
        if (this.layout.targetTop == this.layout.sortTop) {
            sortLeft = targetComboLeft + targetComboWidth + 24;
            sortWidth = (int)MathMax(0, this.layout.contentWidth - (sortLeft - this.layout.contentLeft));
        }

        int labelWidth = (int)MathMin(this.layout.bodyFontSize * 6, sortWidth / 5);
        int orderWidth = (int)MathMax(1, MathMin(116, (sortWidth - labelWidth - gap * 2) / 3));
        int comboWidth = (int)MathMax(0, MathMin(220, sortWidth - labelWidth - orderWidth - gap * 2));
        int comboLeft = sortLeft + labelWidth + gap;
        this.registry.drawLabel("TargetLabel", this.layout.contentLeft, this.layout.targetTop + 3, targetLabelWidth,
            this.layout.bodyFontSize, C'201,211,222', "監視対象", "監視する通貨ペア範囲を選びます。並び順とENTRY優先は維持します。");
        this.registry.drawLabel("SortLabel", sortLeft, this.layout.sortTop + 3, labelWidth,
            this.layout.bodyFontSize, C'201,211,222', "並び順", "並び順を選択し、右のボタンで順序を切り替えます。");
        this.drawButton("SortDirectionButton", comboLeft + comboWidth + gap, this.layout.sortTop,
            orderWidth, DrawMonitorColumnHeader::getSortDirectionText(this.sortOrder), C'42,75,116',
            DrawMonitorColumnHeader::getSortTooltip(this.sortOrder, this.sortOrder.getColumnIndex()) + "\nクリックで順序を反転します。", 26);

        bool comboChanged = false;
        if (this.sortCombo.prepare(this.chartId, this.objectPrefix + "SortBox", comboLeft,
                this.layout.sortTop, comboWidth, this.layout.bodyFontSize, this.sortOrder.getColumnIndex(), comboChanged,
                false, true)) {
            this.registry.removeObject(this.objectPrefix + "SortComboError");
        } else {
            this.registry.drawLabel("SortComboError", comboLeft, this.layout.sortTop + 3, comboWidth,
                this.layout.bodyFontSize, clrOrange, "選択欄を表示できません",
                "並び順の選択欄を作成できません。画面幅を広げるか、列見出しをクリックして並べ替えてください。");
        }

        if (comboChanged) {
            this.registry.changed = true;
        }

        if (this.targetCombo.prepare(this.chartId, this.objectPrefix + "PairBox", targetComboLeft,
                this.layout.targetTop, targetComboWidth, this.layout.bodyFontSize, (int)this.targetMode, comboChanged,
                true, true)) {
            this.registry.removeObject(this.objectPrefix + "TargetComboError");
        } else {
            this.registry.drawLabel("TargetComboError", targetComboLeft, this.layout.targetTop + 3, targetComboWidth,
                this.layout.bodyFontSize, clrOrange, "選択欄を表示できません",
                "監視対象の選択欄を作成できません。画面幅を広げて再確認してください。");
        }

        if (comboChanged) {
            this.registry.changed = true;
        }
    }

    /**
     * マウス通知を解除する前に両コンボを破棄する。
     */
    void destroy() {
        this.sortCombo.destroy();
        this.targetCombo.destroy();
        this.headerKey = "";
        this.initialized = false;
        this.registry = NULL;
        this.layout = NULL;
    }

private:
    /** 一覧と共用する描画先。 */
    DrawMonitorObjectRegistry *registry;

    /** 一覧全体の配置。 */
    ZigZagElliotMonitorLayout *layout;

    /** 描画先チャートID。 */
    long chartId;

    /** オブジェクト名の接頭辞。 */
    string objectPrefix;

    /** タイトルに表示する端末名。 */
    string titlePrefix;

    /** 描画先が設定済みの場合true。 */
    bool initialized;

    /** 利用者が指定した基準フォントサイズ。 */
    int requestedFontSize;

    /** 最後に正常反映した見出しの配置・表示設定。 */
    string headerKey;

    /** 並び順選択の標準コンボボックス。 */
    DrawZigZagElliotMonitorSortCombo sortCombo;

    /** 監視対象選択の標準コンボボックス。 */
    DrawZigZagElliotMonitorSortCombo targetCombo;

    /**
     * 端末名・監視対象と操作ボタンをまとめて描画する。
     */
    void drawToolbar(const int fromStateCount, const bool fromMonitoring, const bool fromAutoOpen) {
        string title = this.titlePrefix + "通貨監視 " + ZigZagElliotMonitorTarget::getLabel(this.targetMode)
            + StringFormat(" / 対象%d / ", fromStateCount) + MonitorFrame::label();

        string monitorText = "監視：OFF";
        color monitorColor = C'70,75,83';
        if (fromMonitoring) {
            monitorText = "監視：ON";
            monitorColor = C'22,91,81';
        }

        string autoText = "自動表示：OFF";
        color autoColor = C'70,75,83';
        if (fromAutoOpen) {
            autoText = "自動表示：ON";
            autoColor = C'42,75,116';
        }

        string entryPriorityText = "ENTRY優先：OFF";
        color entryPriorityColor = C'70,75,83';
        if (this.sortOrder.isEntryPriority()) {
            entryPriorityText = "ENTRY優先：ON";
            entryPriorityColor = C'42,75,116';
        }

        this.registry.drawLabel("Title", this.layout.contentLeft, this.layout.panelTop + 11, this.layout.titleWidth,
            this.layout.bodyFontSize + 2, clrWhiteSmoke, title, title + "\n" + MonitorFrame::label() + "新バーごとに現行" + MonitorFrame::label() + "条件のエントリー判定を監視します。");
        string viewText = "監視一覧";
        if (this.detailView) {
            viewText = "判定内訳";
        }

        this.drawButton("ViewButton", this.layout.viewButtonLeft, this.layout.buttonTop, this.layout.buttonWidth,
            viewText, C'42,75,116', "監視一覧と判定内訳を切り替えます。");
        this.drawButton("MonitorButton", this.layout.monitorButtonLeft, this.layout.buttonTop, this.layout.buttonWidth,
            monitorText, monitorColor, "監視のON/OFF。OFF中は最後の判定を保持します。");
        this.drawButton("AutoButton", this.layout.autoButtonLeft, this.layout.buttonTop, this.layout.buttonWidth,
            autoText, autoColor, "同じ" + MonitorFrame::label() + "の全通貨確認後、ENTRY優先候補を1ペア自動表示します。ONへの切替は次の選定から反映します。");
        this.drawButton("EntryPriorityButton", this.layout.entryPriorityButtonLeft, this.layout.buttonTop, this.layout.buttonWidth,
            entryPriorityText, entryPriorityColor,
            "ONは今回の" + MonitorFrame::label() + "で判定済みのENTRYを先頭にし、各グループ内を選択列で並べます。"
                + "\nOFFは全通貨を選択列で並べます。前回" + MonitorFrame::label() + "のENTRYは優先しません。");
    }

    /**
     * 表示モードと並び順を列見出しへ反映する。
     */
    void drawColumnHeaders() {
        DrawMonitorColumnHeader::draw(*this.registry, *this.layout, this.objectPrefix, this.sortOrder, this.detailView);
    }

    /**
     * ボタンの表示だけを更新する。押下状態の解除はイベント処理側が行う。
     */
    void drawButton(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromWidth, const string fromText, const color fromBackground, const string fromTooltip,
            const int fromHeight = 27) {
        this.registry.drawButton(fromSuffix, fromLeft, fromTop, fromWidth, fromText, fromBackground,
            fromTooltip, fromHeight, this.layout.bodyFontSize);
    }
};

#endif // MSTNG_DRAW_MONITOR_HEADER_MQH
