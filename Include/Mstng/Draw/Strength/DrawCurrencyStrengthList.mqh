//+------------------------------------------------------------------+
//|                                     DrawCurrencyStrengthList.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_LIST_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_LIST_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculator.mqh>
#include <Mstng\Strength\CurrencyStrengthSortType.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 通貨別の相対強弱を順位付き一覧としてチャートへ描画する。
 */
class DrawCurrencyStrengthList {
public:
    /**
     * 描画対象チャートと表示位置を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。0の場合はカレント。
     * @param fromXDistance チャート左端からの距離。
     * @param fromYDistance チャート上端からの距離。
     * @param fromSortType 並び替え基準。
     * @param fromInstanceKey 同一チャート内のインスタンス識別子。
     * @param fromShowTimeFrameScores MN1からM5までの時間足別スコアを表示する場合true。
     */
    DrawCurrencyStrengthList(
        long fromChartId = 0,
        int fromXDistance = 12,
        int fromYDistance = 12,
        CurrencyStrengthSortType fromSortType = CURRENCY_STRENGTH_SORT_TOTAL,
        string fromInstanceKey = "",
        bool fromShowTimeFrameScores = true
    ) {
        this.chartId = fromChartId;
        string baseObjectPrefix = Constant::PREFIX_FIXED + "CurrencyStrengthList_";

        if (fromInstanceKey != "") {
            baseObjectPrefix += fromInstanceKey + "_";
        }

        int instanceIndex = 0;
        this.objectPrefix = baseObjectPrefix + IntegerToString(instanceIndex) + "_";

        while (ObjectFind(this.chartId, this.objectPrefix + "Panel") >= 0) {
            instanceIndex++;
            this.objectPrefix = baseObjectPrefix
                + IntegerToString(instanceIndex)
                + "_";
        }

        this.created = false;
        this.createdRowCount = 0;
        this.createdPanelHeight = 0;
        this.collapsed = false;

        this.corner = CORNER_LEFT_UPPER;
        this.xDistance = fromXDistance;
        this.yDistance = fromYDistance;
        this.sortColumn = this.getInitialSortColumn(fromSortType);
        this.sortAscending = false;
        this.sortHeadersDirty = true;
        this.showTimeFrameScores = fromShowTimeFrameScores;
        this.panelWidth = 800;
        if (!this.showTimeFrameScores) {
            this.panelWidth -= this.getFullColumnLeftOffset(9)
                - this.getFullColumnLeftOffset(2);
        }

        this.headerHeight = 25;
        this.columnHeaderYDistance = 39;
        this.separatorYDistance = 58;
        this.firstRowYDistance = 65;
        this.rowHeight = 19;
        this.bottomPadding = 10;

        this.fontName = "MS Gothic";
        this.titleFontSize = 11;
        this.bodyFontSize = 10;

        this.panelBackgroundColor = C'18,18,18';
        this.headerBackgroundColor = C'56,74,104';
        this.borderColor = clrDimGray;
        this.titleColor = clrWhite;
        this.headerColor = C'180,180,180';
        this.normalColor = clrWhiteSmoke;
        this.mutedColor = C'130,130,130';
        this.buyColor = clrAqua;
        this.sellColor = clrHotPink;
        this.warningColor = clrGold;
    }

    /**
     * 保持しているチャートオブジェクトを破棄する。
     */
    ~DrawCurrencyStrengthList() {
        if (this.created) {
            this.destroyObjects();
        }
    }

    /**
     * 通貨強弱ランキングを描画する。
     *
     * @param fromCalculator 描画対象の集計結果。NULLの場合は集計待ちを表示する。
     * @return 描画に成功した場合true。
     */
    bool draw(CurrencyStrengthCalculator *fromCalculator) {
        if (this.collapsed) {
            return this.drawHeaderOnly();
        }

        if (fromCalculator == NULL) {
            return this.drawHeaderOnly();
        }

        int total = fromCalculator.size();

        if (total <= 0) {
            return this.drawHeaderOnly();
        }

        if (!this.created || this.createdRowCount != total) {
            if (!this.create(total, fromCalculator)) {
                return false;
            }
        }

        if (!this.updateSortHeaders(fromCalculator)) {
            return false;
        }

        int displayOrder[];
        this.buildDisplayOrder(fromCalculator, displayOrder);

        this.updateTitle(fromCalculator);
        bool isRankingValid = fromCalculator.validPairCount
            == fromCalculator.getExpectedPairCount();

        for (int i = 0; i < total; i++) {
            CurrencyStrengthInfo *currencyStrengthInfo =
                fromCalculator.getInfo(displayOrder[i]);
            this.drawRow(i, currencyStrengthInfo, isRankingValid);
        }

        this.updateSummary(fromCalculator);
        DrawChartRedrawBatch::request(this.chartId);

        return true;
    }

    /**
     * 一覧パネル専用のチャートオブジェクトを削除する。
     */
    void clear() {
        this.destroyObjects();
        DrawChartRedrawBatch::request(this.chartId);
    }

    /**
     * 開閉状態を反映し、次回描画でパネルを作り直す。
     * 再描画要求は呼び出し側の表示更新へまとめる。
     *
     * @param fromCollapsed 折りたたむ場合true。
     */
    void setCollapsed(const bool fromCollapsed) {
        if (this.collapsed == fromCollapsed) {
            return;
        }

        this.collapsed = fromCollapsed;
        this.destroyObjects();
    }

    /**
     * スコア本文を折りたたんでいるか取得する。
     *
     * @return 折りたたみ中の場合true。
     */
    bool isCollapsed() const {
        return this.collapsed;
    }

    /**
     * このパネルのタイトル文字・背景のクリックで開閉する。
     *
     * @param fromObjectName クリックされたオブジェクト名。
     * @param fromAllowOtherInstances 単独配置を確認して旧描画を除去した直後のみtrue。
     * @return 開閉状態を変更した場合true。
     */
    bool handleToggleClick(const string fromObjectName, const bool fromAllowOtherInstances = false) {
        bool isTitle = fromObjectName == this.objectPrefix + "Title"
            || fromObjectName == this.objectPrefix + "TitleBackground";
        if (!isTitle && fromAllowOtherInstances
                && StringFind(fromObjectName, Constant::PREFIX_FIXED + "CurrencyStrengthList_") == 0) {
            int nameLength = StringLen(fromObjectName);
            isTitle = StringSubstr(fromObjectName, nameLength - StringLen("_Title")) == "_Title"
                || StringSubstr(fromObjectName, nameLength - StringLen("_TitleBackground")) == "_TitleBackground";
        }

        if (!this.created || !isTitle) {
            return false;
        }

        this.setCollapsed(!this.collapsed);

        return true;
    }

    /**
     * 表示中のスコア列見出しで並び替える。別列は降順、同じ列は昇順・降順を切り替える。
     * 保持済み集計値による再描画は呼び出し側で行う。
     *
     * @param fromObjectName クリックされたオブジェクト名。
     * @return 自分のスコア見出しを処理した場合true。
     */
    bool handleSortClick(const string fromObjectName) {
        if (!this.created || this.collapsed || this.createdRowCount <= 0) {
            return false;
        }

        for (int i = 2; i <= 14; i++) {
            if (!this.isColumnVisible(i) || fromObjectName != this.getHeaderObjectName(i)) {
                continue;
            }

            bool ascending = false;
            if (i == this.sortColumn) {
                ascending = !this.sortAscending;
            }

            this.setSortSelection(i, ascending);

            return true;
        }

        return false;
    }

    /**
     * 保存対象となる選択列を返す。2～8はMN1～M5、9～14は合成スコア。
     */
    int getSortColumn() const {
        return this.sortColumn;
    }

    /**
     * 選択列の小さいスコアから表示する場合trueを返す。
     */
    bool isSortAscending() const {
        return this.sortAscending;
    }

    /**
     * 並び替えの保存状態を復元する。非表示・対象外の列はTOTAL降順へ戻す。
     * 計算結果や他パネルの順位は変更しない。
     */
    void setSortSelection(const int fromColumnIndex, const bool fromAscending) {
        int selectedColumn = fromColumnIndex;
        bool ascending = fromAscending;
        if (selectedColumn < 2 || selectedColumn > 14 || !this.isColumnVisible(selectedColumn)) {
            selectedColumn = 14;
            ascending = false;
        }

        if (this.sortColumn == selectedColumn && this.sortAscending == ascending) {
            return;
        }

        this.sortColumn = selectedColumn;
        this.sortAscending = ascending;
        this.sortHeadersDirty = true;
    }

    /**
     * 保存チャートなどに残った別採番のスコア描画を除去する。
     * 呼び出し側で、初期化後に同系統インジケーターの単独配置を確認すること。
     *
     * @return 旧描画の除去に成功した場合true。
     */
    bool clearOtherInstances() {
        string familyPrefix = Constant::PREFIX_FIXED + "CurrencyStrengthList_";
        bool succeeded = true;
        bool changed = false;
        int total = ObjectsTotal(this.chartId, 0, -1);
        if (total < 0) {
            return false;
        }

        for (int i = total - 1; i >= 0; i--) {
            string objectName = ObjectName(this.chartId, i, 0, -1);
            if (StringFind(objectName, familyPrefix) != 0
                    || StringFind(objectName, this.objectPrefix) == 0) {
                continue;
            }

            if (ObjectDelete(this.chartId, objectName)) {
                changed = true;
            } else {
                succeeded = false;
            }
        }

        if (changed) {
            DrawChartRedrawBatch::request(this.chartId);
        }

        return succeeded;
    }

    /**
     * 開閉状態と表示列に応じたパネル幅を取得する。
     *
     * @return パネル幅。単位はピクセル。
     */
    int getPanelWidth() const {
        if (this.collapsed) {
            return 200;
        }

        return this.panelWidth;
    }

    /**
     * 直近の描画で確定した高さを取得する。未描画時は見出し分を返す。
     *
     * @return パネルの高さ。単位はピクセル。
     */
    int getPanelHeight() const {
        if (this.createdPanelHeight > 0) {
            return this.createdPanelHeight;
        }

        return this.headerHeight + 2;
    }

private:
    /** 描画対象チャートID。 */
    long chartId;

    /** 一覧パネル専用オブジェクト名プレフィックス。 */
    string objectPrefix;

    /** パネル生成済みの場合true。 */
    bool created;

    /** 生成済みの行数。 */
    int createdRowCount;

    /** 作成したパネル背景の高さ。未描画時は0。 */
    int createdPanelHeight;

    /** 本文を隠し、開くための見出しだけ表示する場合true。 */
    bool collapsed;

    /** セルへ反映済みの文字列。行番号と列番号から求めた位置で保持する。 */
    string cellTexts[];

    /** セルへ反映済みの文字色。 */
    color cellColors[];

    /** セル文字列の反映済み値を利用できる場合true。 */
    bool cellTextValid[];

    /** セル文字色の反映済み値を利用できる場合true。 */
    bool cellColorValid[];

    /** パネル配置基準の角。 */
    ENUM_BASE_CORNER corner;

    /** チャート左端からの距離。 */
    int xDistance;

    /** チャート上端からの距離。 */
    int yDistance;

    /** 一覧の並び替え対象列。2～8は時間足、9～14は合成スコア。 */
    int sortColumn;

    /** 選択列を昇順にする場合true。同点の比較条件は降順時と共通。 */
    bool sortAscending;

    /** 列見出しの選択色・方向記号を再反映する場合true。 */
    bool sortHeadersDirty;

    /** MN1からM5までの時間足別スコアを表示する場合true。 */
    bool showTimeFrameScores;

    /** パネル幅。 */
    int panelWidth;

    /** タイトル背景の高さ。 */
    int headerHeight;

    /** 列ヘッダーのY位置。 */
    int columnHeaderYDistance;

    /** ヘッダー区切り線のY位置。 */
    int separatorYDistance;

    /** データ先頭行のY位置。 */
    int firstRowYDistance;

    /** 1行の高さ。 */
    int rowHeight;

    /** パネル下部余白。 */
    int bottomPadding;

    /** フォント名。 */
    string fontName;

    /** タイトル文字サイズ。 */
    int titleFontSize;

    /** 本文文字サイズ。 */
    int bodyFontSize;

    /** パネル背景色。 */
    color panelBackgroundColor;

    /** タイトル背景色。 */
    color headerBackgroundColor;

    /** 枠線色。 */
    color borderColor;

    /** タイトル文字色。 */
    color titleColor;

    /** 列ヘッダー文字色。 */
    color headerColor;

    /** 通常文字色。 */
    color normalColor;

    /** 補助文字色。 */
    color mutedColor;

    /** 強い方向の文字色。 */
    color buyColor;

    /** 弱い方向の文字色。 */
    color sellColor;

    /** 取得不足の文字色。 */
    color warningColor;

    /**
     * 折りたたみ中、または集計未取得時の見出しを表示する。
     * 同じ見出しだけの状態ではオブジェクトを作り直さない。
     *
     * @return 描画に成功した場合true。
     */
    bool drawHeaderOnly() {
        if (this.created && this.createdRowCount == 0) {
            return true;
        }

        this.destroyObjects();
        int panelHeight = this.headerHeight + 2;
        string titleText = "▶ 通貨強弱スコア";
        if (!this.collapsed) {
            panelHeight = this.columnHeaderYDistance + this.rowHeight + this.bottomPadding;
            titleText = "▼ 通貨強弱スコア";
        }

        if (!this.createHeader(panelHeight, titleText)) {
            this.destroyObjects();

            return false;
        }

        if (!this.collapsed && !this.createLabel(
                this.objectPrefix + "Waiting", 14, this.columnHeaderYDistance,
                this.bodyFontSize, this.warningColor, "集計待ち")) {
            this.destroyObjects();

            return false;
        }

        this.created = true;
        DrawChartRedrawBatch::request(this.chartId);

        return true;
    }

    /**
     * パネル背景と開閉操作用の見出しを生成する。
     *
     * @param fromPanelHeight 本文を含むパネルの高さ。
     * @param fromTitleText 見出し文字列。
     * @return 生成に成功した場合true。
     */
    bool createHeader(const int fromPanelHeight, const string fromTitleText) {
        int displayWidth = this.getPanelWidth();
        if (!this.createRectangle(
                this.objectPrefix + "Panel", this.xDistance, this.yDistance,
                displayWidth, fromPanelHeight, this.panelBackgroundColor, this.borderColor, 0)
                || !this.createRectangle(
                    this.objectPrefix + "TitleBackground", this.xDistance + 1, this.yDistance + 1,
                    displayWidth - 2, this.headerHeight,
                    this.headerBackgroundColor, this.headerBackgroundColor, 1)
                || !this.createLabel(
                    this.objectPrefix + "Title", 14, 5,
                    this.titleFontSize, this.titleColor, fromTitleText)) {
            return false;
        }

        string tooltip = "クリックして通貨強弱スコアを閉じる";
        if (this.collapsed) {
            tooltip = "クリックして通貨強弱スコアを開く";
        }

        this.createdPanelHeight = fromPanelHeight;

        return ObjectSetString(this.chartId, this.objectPrefix + "Title", OBJPROP_TOOLTIP, tooltip)
            && ObjectSetString(this.chartId, this.objectPrefix + "TitleBackground", OBJPROP_TOOLTIP, tooltip);
    }

    /**
     * 指定行数の一覧パネルを生成する。
     *
     * @param fromRowCount 生成するデータ行数。
     * @param fromCalculator 列情報を取得する集計クラス。
     * @return 生成に成功した場合true。
     */
    bool create(
        int fromRowCount,
        CurrencyStrengthCalculator *fromCalculator
    ) {
        this.destroyObjects();

        int cellCount = fromRowCount * this.getColumnCount();
        if (ArrayResize(this.cellTexts, cellCount) != cellCount
                || ArrayResize(this.cellColors, cellCount) != cellCount
                || ArrayResize(this.cellTextValid, cellCount) != cellCount
                || ArrayResize(this.cellColorValid, cellCount) != cellCount) {
            this.destroyObjects();

            return false;
        }

        ArrayInitialize(this.cellTextValid, false);
        ArrayInitialize(this.cellColorValid, false);

        int summarySeparatorYDistance = this.firstRowYDistance
            + (fromRowCount * this.rowHeight)
            + 2;
        int footerSeparatorYDistance = summarySeparatorYDistance
            + this.rowHeight + 10;
        int footerYDistance = footerSeparatorYDistance + 9;
        int panelHeight = footerYDistance + (4 * this.rowHeight)
            + this.bottomPadding;

        if (!this.createHeader(panelHeight, "▼ 通貨強弱スコア")) {
            this.destroyObjects();

            return false;
        }

        for (int i = 0; i < this.getColumnCount(); i++) {
            if (!this.isColumnVisible(i)) {
                continue;
            }

            color columnHeaderColor = this.headerColor;

            if (i == this.sortColumn) {
                columnHeaderColor = this.warningColor;
            }

            if (!this.createLabel(
                this.getHeaderObjectName(i),
                this.getColumnLeftOffset(i),
                this.columnHeaderYDistance,
                this.bodyFontSize,
                columnHeaderColor,
                this.getHeaderText(i, fromCalculator)
            )) {
                this.destroyObjects();

                return false;
            }

            string headerTooltip = "クリックで降順、同じ列の再クリックで昇順／降順を切替";
            if (i == 0) {
                headerTooltip = "表示順の連番です。同点や昇順表示でも1から表示します。強弱の固定順位ではありません。";
            } else if (i == 1) {
                headerTooltip = "通貨コード。文字色はTOTALの正負を示します。並び替え列を変更しても基準は同じです。";
            } else if (i == 15) {
                headerTooltip = "集計対象ペア数。並び替えの対象外です。";
            }

            if (!ObjectSetString(this.chartId, this.getHeaderObjectName(i), OBJPROP_TOOLTIP, headerTooltip)) {
                this.destroyObjects();

                return false;
            }
        }

        if (!this.createRectangle(
            this.objectPrefix + "HeaderSeparator",
            this.xDistance + 12,
            this.yDistance + this.separatorYDistance,
            this.panelWidth - 24,
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        for (int i = 0; i < fromRowCount; i++) {
            int rowYDistance = this.firstRowYDistance + (i * this.rowHeight);

            for (int j = 0; j < this.getColumnCount(); j++) {
                if (!this.isColumnVisible(j)) {
                    continue;
                }

                if (!this.createLabel(
                    this.getCellObjectName(i, j),
                    this.getColumnLeftOffset(j),
                    rowYDistance,
                    this.bodyFontSize,
                    this.normalColor,
                    "-"
                )) {
                    this.destroyObjects();

                    return false;
                }
            }
        }

        if (!this.createRectangle(
            this.objectPrefix + "SummarySeparator",
            this.xDistance + 12,
            this.yDistance + summarySeparatorYDistance,
            this.panelWidth - 24,
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "Summary",
            14,
            summarySeparatorYDistance + 7,
            this.bodyFontSize,
            this.normalColor,
            "-"
        )) {
            this.destroyObjects();

            return false;
        }

        if (!ObjectSetString(this.chartId, this.objectPrefix + "Summary", OBJPROP_TOOLTIP,
                "STRONG／WEAKと通貨ペア候補はTOTAL基準です。選択列の並び順には連動しません。")) {
            this.destroyObjects();

            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "FooterSeparator",
            this.xDistance + 12,
            this.yDistance + footerSeparatorYDistance,
            this.panelWidth - 24,
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        string descriptions[] = {
            "＋は相対的に強い、－は弱い、0は均衡",
            "長期～短期：対象時間足の平均 ／ TOTAL：7時間足の合計",
            "長中期：MN1・W1・D1・H4・H1",
            "中短期：D1・H4・H1・M15・M5"
        };

        for (int i = 0; i < ArraySize(descriptions); i++) {
            if (!this.createLabel(
                this.objectPrefix + "Description" + IntegerToString(i + 1),
                14,
                footerYDistance + (i * this.rowHeight),
                this.bodyFontSize,
                this.mutedColor,
                descriptions[i]
            )) {
                this.destroyObjects();

                return false;
            }
        }

        this.createdRowCount = fromRowCount;
        this.created = true;

        return true;
    }

    /**
     * 矩形ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromXDistance X位置。
     * @param fromYDistance Y位置。
     * @param fromWidth 横幅。
     * @param fromHeight 高さ。
     * @param fromBackgroundColor 背景色。
     * @param fromBorderColor 枠線色。
     * @param fromZOrder Zオーダー。
     * @return 生成に成功した場合true。
     */
    bool createRectangle(
        string fromObjectName,
        int fromXDistance,
        int fromYDistance,
        int fromWidth,
        int fromHeight,
        color fromBackgroundColor,
        color fromBorderColor,
        int fromZOrder
    ) {
        if (!ObjectCreate(this.chartId, fromObjectName, OBJ_RECTANGLE_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XDISTANCE, fromXDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YDISTANCE, fromYDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BGCOLOR, fromBackgroundColor);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromBorderColor);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, fromZOrder);

        return true;
    }

    /**
     * 固定位置ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromLeftOffset パネル左端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromFontSize フォントサイズ。
     * @param fromColor 文字色。
     * @param fromText 表示文字列。
     * @return 生成に成功した場合true。
     */
    bool createLabel(
        string fromObjectName,
        int fromLeftOffset,
        int fromTopOffset,
        int fromFontSize,
        color fromColor,
        string fromText
    ) {
        if (!ObjectCreate(this.chartId, fromObjectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_XDISTANCE,
            this.xDistance + fromLeftOffset
        );
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_YDISTANCE,
            this.yDistance + fromTopOffset
        );
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_TEXT, fromText);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, 2);

        return true;
    }

    /**
     * 選択スコア、総合スコア、通貨コードの優先順で表示順を生成する。
     *
     * @param fromCalculator 集計結果。
     * @param fromDisplayOrder 表示順の格納先。
     */
    void buildDisplayOrder(
        CurrencyStrengthCalculator *fromCalculator,
        int &fromDisplayOrder[]
    ) {
        int total = fromCalculator.size();
        ArrayResize(fromDisplayOrder, total);

        for (int i = 0; i < total; i++) {
            fromDisplayOrder[i] = i;
        }

        if (fromCalculator.validPairCount
                < fromCalculator.getExpectedPairCount()) {
            return;
        }

        for (int i = 1; i < total; i++) {
            int currentIndex = fromDisplayOrder[i];
            CurrencyStrengthInfo *currentInfo = fromCalculator.getInfo(currentIndex);
            int j = i - 1;

            while (j >= 0) {
                CurrencyStrengthInfo *previousInfo =
                    fromCalculator.getInfo(fromDisplayOrder[j]);

                if (previousInfo == NULL || currentInfo == NULL) {
                    break;
                }

                if (!this.shouldShiftDisplayOrder(currentInfo, previousInfo)) {
                    break;
                }

                fromDisplayOrder[j + 1] = fromDisplayOrder[j];
                j--;
            }

            fromDisplayOrder[j + 1] = currentIndex;
        }
    }

    /**
     * 現在要素を直前要素より前へ移動するか判定する。
     *
     * 選択列の昇降順、総合スコア降順、通貨コード昇順の順で比較する。
     * スコア差が0.000001以内の場合は同点として次の比較条件を使用する。
     *
     * @param fromCurrentInfo 現在要素。
     * @param fromPreviousInfo 直前要素。
     * @return 現在要素を前へ移動する場合true。
     */
    bool shouldShiftDisplayOrder(
        CurrencyStrengthInfo *fromCurrentInfo,
        CurrencyStrengthInfo *fromPreviousInfo
    ) {
        if (fromCurrentInfo == NULL || fromPreviousInfo == NULL) {
            return false;
        }

        const double scoreTolerance = 0.000001;
        double scoreDifference = this.getSortScore(fromCurrentInfo)
            - this.getSortScore(fromPreviousInfo);
        if (this.sortAscending) {
            scoreDifference = 0.0 - scoreDifference;
        }

        if (scoreDifference > scoreTolerance) {
            return true;
        }

        if (scoreDifference < 0.0 - scoreTolerance) {
            return false;
        }

        double totalScoreDifference = fromCurrentInfo.getTotalScore()
            - fromPreviousInfo.getTotalScore();

        if (totalScoreDifference > scoreTolerance) {
            return true;
        }

        if (totalScoreDifference < 0.0 - scoreTolerance) {
            return false;
        }

        return StringCompare(
            fromCurrentInfo.currencyName,
            fromPreviousInfo.currencyName
        ) < 0;
    }

    /**
     * 指定通貨の選択中スコアを取得する。
     *
     * @param fromCurrencyStrengthInfo 通貨別集計結果。
     * @return 選択中の並び替えスコア。
     */
    double getSortScore(CurrencyStrengthInfo *fromCurrencyStrengthInfo) {
        if (fromCurrencyStrengthInfo == NULL) {
            return 0.0;
        }

        if (this.sortColumn >= 2 && this.sortColumn <= 8) {
            return fromCurrencyStrengthInfo.getScore(this.sortColumn - 2);
        }

        switch (this.sortColumn) {
            case 9:
                return fromCurrencyStrengthInfo.getLongTermAverageScore();
            case 10:
                return fromCurrencyStrengthInfo.getLongMediumTermAverageScore();
            case 11:
                return fromCurrencyStrengthInfo.getMediumTermAverageScore();
            case 12:
                return fromCurrencyStrengthInfo.getMediumShortTermAverageScore();
            case 13:
                return fromCurrencyStrengthInfo.getShortTermAverageScore();
            case 14:
                return fromCurrencyStrengthInfo.getTotalScore();
        }

        return fromCurrencyStrengthInfo.getTotalScore();
    }

    /**
     * 選択中の並び替え名を取得する。
     *
     * @param fromCalculator 時間足名を取得する集計クラス。
     * @return タイトル表示用の並び替え名。
     */
    string getSortTypeText(CurrencyStrengthCalculator *fromCalculator) {
        string sortName = "合計";
        if (this.sortColumn >= 2 && this.sortColumn <= 8) {
            sortName = TimeUtil::convertTimeFrameToString(fromCalculator.getTimeFrame(this.sortColumn - 2));
        } else {
            switch (this.sortColumn) {
                case 9: sortName = "長期"; break;
                case 10: sortName = "長中期"; break;
                case 11: sortName = "中期"; break;
                case 12: sortName = "中短期"; break;
                case 13: sortName = "短期"; break;
            }
        }

        if (this.sortAscending) {
            return sortName + "昇順";
        }

        return sortName + "降順";
    }

    /**
     * 既存の入力設定を初期選択列へ変換する。
     *
     * @param fromSortType 従来の並び替え設定。
     * @return 初期選択列。未知の設定はTOTAL。
     */
    int getInitialSortColumn(const CurrencyStrengthSortType fromSortType) {
        switch (fromSortType) {
            case CURRENCY_STRENGTH_SORT_LONG:
                return 9;
            case CURRENCY_STRENGTH_SORT_LONG_MEDIUM:
                return 10;
            case CURRENCY_STRENGTH_SORT_MEDIUM:
                return 11;
            case CURRENCY_STRENGTH_SORT_MEDIUM_SHORT:
                return 12;
            case CURRENCY_STRENGTH_SORT_SHORT:
                return 13;
            case CURRENCY_STRENGTH_SORT_TOTAL:
                return 14;
        }

        return 14;
    }

    /**
     * 並び替えの変更時と生成後だけ、見出しの選択色と方向記号を反映する。
     *
     * @param fromCalculator 時間足名を取得する集計クラス。
     * @return 対象見出しの反映に成功した場合true。
     */
    bool updateSortHeaders(CurrencyStrengthCalculator *fromCalculator) {
        if (!this.sortHeadersDirty) {
            return true;
        }

        for (int i = 2; i <= 14; i++) {
            if (!this.isColumnVisible(i)) {
                continue;
            }

            string text = this.getHeaderText(i, fromCalculator);
            color textColor = this.headerColor;
            if (i == this.sortColumn) {
                textColor = this.warningColor;
                if (this.sortAscending) {
                    text += "▲";
                } else {
                    text += "▼";
                }
            }

            string objectName = this.getHeaderObjectName(i);
            if (!ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, text)
                    || !ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, textColor)) {
                return false;
            }
        }

        this.sortHeadersDirty = false;

        return true;
    }

    /**
     * 1通貨分の行を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromCurrencyStrengthInfo 通貨別集計結果。
     * @param fromIsRankingValid 順位を表示できる場合true。
     */
    void drawRow(
        int fromRowIndex,
        CurrencyStrengthInfo *fromCurrencyStrengthInfo,
        bool fromIsRankingValid
    ) {
        if (fromCurrencyStrengthInfo == NULL) {
            for (int i = 0; i < this.getColumnCount(); i++) {
                this.setCell(fromRowIndex, i, "-", this.mutedColor);
            }

            return;
        }

        double totalScore = fromCurrencyStrengthInfo.getTotalScore();
        int coverage = fromCurrencyStrengthInfo.getSampleCount(0);
        string rankText = "-";

        if (fromIsRankingValid) {
            rankText = IntegerToString(fromRowIndex + 1);
        }

        this.setCell(fromRowIndex, 0, rankText, this.mutedColor);
        this.setCell(
            fromRowIndex,
            1,
            fromCurrencyStrengthInfo.currencyName,
            this.getScoreColor(totalScore)
        );

        for (int i = 0; i < 7; i++) {
            int sampleCount = fromCurrencyStrengthInfo.getSampleCount(i);
            double score = fromCurrencyStrengthInfo.getScore(i);
            this.setCell(
                fromRowIndex,
                i + 2,
                this.formatScore(score, sampleCount),
                this.getScoreColor(score)
            );
        }

        this.setCell(
            fromRowIndex,
            9,
            this.formatAverageScore(
                fromCurrencyStrengthInfo.getLongTermAverageScore(),
                coverage
            ),
            this.getScoreColor(
                fromCurrencyStrengthInfo.getLongTermAverageScore()
            )
        );
        this.setCell(
            fromRowIndex,
            10,
            this.formatAverageScore(
                fromCurrencyStrengthInfo.getLongMediumTermAverageScore(),
                coverage
            ),
            this.getScoreColor(
                fromCurrencyStrengthInfo.getLongMediumTermAverageScore()
            )
        );
        this.setCell(
            fromRowIndex,
            11,
            this.formatAverageScore(
                fromCurrencyStrengthInfo.getMediumTermAverageScore(),
                coverage
            ),
            this.getScoreColor(
                fromCurrencyStrengthInfo.getMediumTermAverageScore()
            )
        );
        this.setCell(
            fromRowIndex,
            12,
            this.formatAverageScore(
                fromCurrencyStrengthInfo.getMediumShortTermAverageScore(),
                coverage
            ),
            this.getScoreColor(
                fromCurrencyStrengthInfo.getMediumShortTermAverageScore()
            )
        );
        this.setCell(
            fromRowIndex,
            13,
            this.formatAverageScore(
                fromCurrencyStrengthInfo.getShortTermAverageScore(),
                coverage
            ),
            this.getScoreColor(
                fromCurrencyStrengthInfo.getShortTermAverageScore()
            )
        );
        this.setCell(
            fromRowIndex,
            14,
            this.formatScore(
                totalScore,
                fromCurrencyStrengthInfo.getTotalSampleCount()
            ),
            this.getScoreColor(totalScore)
        );

        color coverageColor = this.normalColor;

        if (coverage < 7) {
            coverageColor = this.warningColor;
        }

        this.setCell(
            fromRowIndex,
            15,
            IntegerToString(coverage),
            coverageColor
        );
    }

    /**
     * タイトルを更新する。
     *
     * @param fromCalculator 集計結果。
     */
    void updateTitle(CurrencyStrengthCalculator *fromCalculator) {
        string voteWeightModeText = "均等";
        if (fromCalculator.getVoteWeightMode() == CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED) {
            voteWeightModeText = "重み付き";
        }

        string titleText = StringFormat(
            "▼ 通貨強弱スコア［%s］  %d/%d  %s",
            voteWeightModeText,
            fromCalculator.validPairCount,
            fromCalculator.getExpectedPairCount(),
            this.getSortTypeText(fromCalculator)
        );

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "Title",
            OBJPROP_TEXT,
            titleText
        );
    }

    /**
     * 最強通貨、最弱通貨および売買候補を更新する。
     *
     * @param fromCalculator 集計結果。
     */
    void updateSummary(CurrencyStrengthCalculator *fromCalculator) {
        CurrencyStrengthInfo *strongest = fromCalculator.getStrongest();
        CurrencyStrengthInfo *weakest = fromCalculator.getWeakest();
        string summaryText = StringFormat(
            "WAITING DATA %d/%d",
            fromCalculator.validPairCount,
            fromCalculator.getExpectedPairCount()
        );
        color summaryColor = this.warningColor;

        if (fromCalculator.validPairCount == fromCalculator.getExpectedPairCount()
                && strongest != NULL
                && weakest != NULL) {
            double scoreDifference = MathAbs(
                strongest.getTotalScore() - weakest.getTotalScore()
            );

            if (scoreDifference < 0.1) {
                summaryText = "NO CLEAR STRENGTH";
            } else {
                summaryText = StringFormat(
                    "STRONG %s %s   WEAK %s %s   %s",
                    strongest.currencyName,
                    this.formatScore(strongest.getTotalScore(), strongest.getTotalSampleCount()),
                    weakest.currencyName,
                    this.formatScore(weakest.getTotalScore(), weakest.getTotalSampleCount()),
                    fromCalculator.getPairSignalText()
                );
                summaryColor = this.normalColor;
            }
        }

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "Summary",
            OBJPROP_TEXT,
            summaryText
        );
        ObjectSetInteger(
            this.chartId,
            this.objectPrefix + "Summary",
            OBJPROP_COLOR,
            summaryColor
        );
    }

    /**
     * セルの文字列と色のうち、前回の反映値から変わった項目だけ更新する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setCell(
        int fromRowIndex,
        int fromColumnIndex,
        string fromText,
        color fromColor
    ) {
        if (!this.isColumnVisible(fromColumnIndex)) {
            return;
        }

        int cellIndex = fromRowIndex * this.getColumnCount() + fromColumnIndex;
        if (cellIndex < 0 || cellIndex >= ArraySize(this.cellTexts)) {
            return;
        }

        bool updateText = !this.cellTextValid[cellIndex]
            || this.cellTexts[cellIndex] != fromText;
        bool updateColor = !this.cellColorValid[cellIndex]
            || this.cellColors[cellIndex] != fromColor;
        if (!updateText && !updateColor) {
            return;
        }

        string objectName = this.getCellObjectName(fromRowIndex, fromColumnIndex);
        if (updateText && ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, fromText)) {
            this.cellTexts[cellIndex] = fromText;
            this.cellTextValid[cellIndex] = true;
        }

        if (updateColor && ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, fromColor)) {
            this.cellColors[cellIndex] = fromColor;
            this.cellColorValid[cellIndex] = true;
        }
    }

    /**
     * スコアを符号付き文字列へ変換する。
     *
     * @param fromScore 強弱スコア。
     * @param fromSampleCount 有効票数。
     * @return 表示文字列。有効票がない場合はハイフン。
     */
    string formatScore(double fromScore, int fromSampleCount) {
        if (fromSampleCount <= 0) {
            return "-";
        }

        string scoreText = DoubleToString(fromScore, 0);

        if (fromScore > 0.0) {
            scoreText = "+" + scoreText;
        }

        return scoreText;
    }

    /**
     * 平均スコアを小数2桁の符号付き文字列へ変換する。
     *
     * @param fromScore 平均スコア。
     * @param fromSampleCount 有効票数。
     * @return 表示文字列。有効票がない場合はハイフン。
     */
    string formatAverageScore(double fromScore, int fromSampleCount) {
        if (fromSampleCount <= 0) {
            return "-";
        }

        string scoreText = DoubleToString(fromScore, 2);

        if (fromScore > 0.0) {
            scoreText = "+" + scoreText;
        }

        return scoreText;
    }

    /**
     * スコアに対応する文字色を取得する。
     *
     * @param fromScore 強弱スコア。
     * @return 文字色。
     */
    color getScoreColor(double fromScore) {
        if (fromScore > 0.0) {
            return this.buyColor;
        }

        if (fromScore < 0.0) {
            return this.sellColor;
        }

        return this.mutedColor;
    }

    /**
     * 全列数を取得する。
     *
     * @return 全列数。
     */
    int getColumnCount() {
        return 16;
    }

    /**
     * 指定列を表示するか判定する。
     *
     * @param fromColumnIndex 列番号。2から8がMN1からM5の列。
     * @return 表示対象の場合true。
     */
    bool isColumnVisible(const int fromColumnIndex) {
        return this.showTimeFrameScores || fromColumnIndex < 2 || fromColumnIndex > 8;
    }

    /**
     * 列の左位置を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @return パネル左端からの位置。
     */
    int getColumnLeftOffset(int fromColumnIndex) {
        int leftOffset = this.getFullColumnLeftOffset(fromColumnIndex);
        if (!this.showTimeFrameScores && fromColumnIndex >= 9) {
            leftOffset -= this.getFullColumnLeftOffset(9)
                - this.getFullColumnLeftOffset(2);
        }

        return leftOffset;
    }

    /**
     * 全列表示時の列の左位置を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @return パネル左端からの位置。
     */
    int getFullColumnLeftOffset(int fromColumnIndex) {
        switch (fromColumnIndex) {
            case 0:
                return 14;
            case 1:
                return 38;
            case 2:
                return 80;
            case 3:
                return 122;
            case 4:
                return 164;
            case 5:
                return 206;
            case 6:
                return 248;
            case 7:
                return 290;
            case 8:
                return 332;
            case 9:
                return 380;
            case 10:
                return 436;
            case 11:
                return 508;
            case 12:
                return 564;
            case 13:
                return 644;
            case 14:
                return 700;
            case 15:
                return 760;
        }

        return 14;
    }

    /**
     * 列ヘッダー文字列を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @param fromCalculator 時間足情報を取得する集計クラス。
     * @return 列ヘッダー文字列。
     */
    string getHeaderText(
        int fromColumnIndex,
        CurrencyStrengthCalculator *fromCalculator
    ) {
        if (fromColumnIndex == 0) {
            return "#";
        }

        if (fromColumnIndex == 1) {
            return "CCY";
        }

        if (2 <= fromColumnIndex && fromColumnIndex <= 8) {
            return TimeUtil::convertTimeFrameToString(
                fromCalculator.getTimeFrame(fromColumnIndex - 2)
            );
        }

        if (fromColumnIndex == 9) {
            return "LONG";
        }

        if (fromColumnIndex == 10) {
            return "LONG-MID";
        }

        if (fromColumnIndex == 11) {
            return "MID";
        }

        if (fromColumnIndex == 12) {
            return "MID-SHORT";
        }

        if (fromColumnIndex == 13) {
            return "SHORT";
        }

        if (fromColumnIndex == 14) {
            return "TOTAL";
        }

        if (fromColumnIndex == 15) {
            return "N";
        }

        return "";
    }

    /**
     * 列ヘッダーのオブジェクト名を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getHeaderObjectName(int fromColumnIndex) {
        return this.objectPrefix + "Header_" + IntegerToString(fromColumnIndex);
    }

    /**
     * セルのオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getCellObjectName(int fromRowIndex, int fromColumnIndex) {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_Column_" + IntegerToString(fromColumnIndex);
    }

    /**
     * 一覧パネル専用オブジェクトを削除する。
     */
    void destroyObjects() {
        ObjectsDeleteAll(this.chartId, this.objectPrefix, 0, -1);
        this.created = false;
        this.createdRowCount = 0;
        this.createdPanelHeight = 0;
        this.sortHeadersDirty = true;
        ArrayFree(this.cellTexts);
        ArrayFree(this.cellColors);
        ArrayFree(this.cellTextValid);
        ArrayFree(this.cellColorValid);
    }
};

#endif
