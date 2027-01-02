//+------------------------------------------------------------------+
//|                                            ElliotPanelLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_LAYOUT_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_LAYOUT_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelRowSelection.mqh>
#include <Mstng\Draw\Panel\Table\ElliotPanelColumnLayout.mqh>

/**
 * 現在・保存の共通パネルの寸法と各領域の配置を計算する。
 * チャート操作や表示状態を持たず、setChartSize成功後にcalculateで内容の配置を決定する。
 */
class ElliotPanelLayout {
public:
    /** パネル左端。 */
    int panelLeft;

    /** パネル上端。 */
    int panelTop;

    /** パネル幅。 */
    int panelWidth;

    /** 幅切替ボタンの左端。非表示時は0。 */
    int widthButtonLeft;

    /** 保存観測の表示行切替ボタンの左端。非表示時は0。 */
    int savedRowsButtonLeft;

    /** パネル高さ。 */
    int panelHeight;

    /** 上下余白を除いた利用可能な高さ。 */
    int availableHeight;

    /** 一覧の行数。 */
    int rowCount;

    /** 選択行の追加指標数。 */
    int extraCount;

    /** 操作・日時を含むヘッダーの高さ。 */
    int headerHeight;

    /** 表の行高。 */
    int rowHeight;

    /** 表の上段見出しの高さ。 */
    int groupHeaderHeight;

    /** 詳細・追加指標の行高。 */
    int detailRowHeight;

    /** 詳細・追加指標の列数。 */
    int detailColumns;

    /** JPY換算を表示する場合は13項目、省略する場合は12項目。 */
    int detailCount;

    /** 親波と最新点の比較欄に確保する高さ。 */
    int parentComparisonHeight;

    /** 一覧を表示できる場合true。 */
    bool showTable;

    /** 選択行の詳細を表示できる場合true。 */
    bool showDetails;

    /** H1統計の内容まで表示できる場合true。 */
    bool showStatistics;

    /** H1統計の開閉ボタンの上端。 */
    int statisticsTop;

    /** H1統計欄の確保高。閉じた場合は28px。 */
    int statisticsHeight;

    /** 内容領域の左端。 */
    int contentLeft;

    /** 内容領域の幅。 */
    int contentWidth;

    /** 一覧見出しの上端。 */
    int tableTop;

    /** 詳細見出しの上端。 */
    int detailTop;

    /** 通貨強弱見出しの上端。 */
    int strengthTop;

    /** 追加指標見出しの上端。 */
    int extrasTop;

    /** 操作説明の上端。 */
    int hintTop;

    /** タイトルに使用できる幅。 */
    int titleWidth;

    /** 前後移動ボタンの上端。 */
    int navigationTop;

    /** 前後移動ボタンの左端。 */
    int navigationLeft;

    /** 前後移動ボタン一個分の幅。 */
    int navigationWidth;

    /** 閉じるボタンの左端。 */
    int closeLeft;

    /** 日時の上端。 */
    int timeTop;

    /** 補足情報の上端。 */
    int metadataTop;

    /** 詳細・追加指標一列分の幅。 */
    int detailItemWidth;

    /** 通貨強弱一列分の幅。 */
    int strengthItemWidth;

    /** 共通5列の相対横位置。 */
    int columnXs[5];

    /** 共通5列の幅。 */
    int columnWidths[5];

    /** GMMA2列の相対横位置。 */
    int gmmaColumnXs[2];

    /** GMMA2列の幅。 */
    int gmmaColumnWidths[2];

    /** 親波3列の相対横位置。 */
    int parentColumnXs[3];

    /** 親波3列の幅。 */
    int parentColumnWidths[3];

    /** 表の文字サイズ。 */
    int tableFontSize;

    /** 通常版で最大648pxのコンパクトな波動一覧を使用する。 */
    bool compact;

    /** Elliot欄を項目別表示する場合true。 */
    bool splitElliot;

    /**
     * チャート寸法から外枠を決め、選択状態を扱う前に最小サイズを確認する。
     *
     * @return パネルの最小幅・高さを確保できる場合true。
     */
    bool setChartSize(const int fromWidth, const int fromHeight, const int fromTop = 12,
            const int fromLeft = 12, const bool fromCompact = false) {
        this.panelLeft = MathMax(12, fromLeft);
        this.panelTop = MathMax(12, fromTop);
        this.compact = fromCompact;
        this.panelWidth = MathMin(ElliotPanelColumnLayout::maximumWidth(fromCompact), fromWidth - this.panelLeft - 12);

        this.availableHeight = fromHeight - this.panelTop - 12;

        return this.panelWidth >= 160 && this.availableHeight >= 80;
    }

    /**
     * 利用可能な領域から選択行と配置を決定する。操作状態は呼び出し側で更新する。
     */
    static bool preparePanel(ElliotPanelLayout &fromLayout, const ElliotPanelData &fromData,
            const ElliotPanelControls &fromControls, const int fromChartWidth, const int fromChartHeight,
            const int fromBottomReservedHeight, const int fromTop, const int fromFallbackLeft,
            int &fromSelectedIndex) {
        if (!fromLayout.setChartSize(fromChartWidth, fromChartHeight - fromBottomReservedHeight,
                fromTop, 12, fromControls.compact)) {
            return false;
        }

        int rows = fromControls.visibleRows(fromData);
        fromSelectedIndex = ElliotPanelRowSelection::resolveSelectedIndex(fromData, fromControls.selectedTimeFrame, rows);
        calculatePanel(fromLayout, fromData, fromSelectedIndex, fromControls.expanded,
            fromControls.statisticsExpanded, fromChartWidth, fromChartHeight, fromFallbackLeft, rows);
        fromLayout.reserveWidthButton(fromControls.widthSwitch);
        if (fromControls.savedChartRows(fromData) < fromData.rowCount) {
            fromLayout.reserveSavedRowsButton();
        }

        return true;
    }

    /**
     * 最小サイズ確認後に、選択行と展開状態から共通パネルの配置を確定する。
     * 通常位置で表示できる統計を維持したまま詳細を出せる場合だけ、横の空き領域を使う。
     * @param fromLayout setChartSizeで通常位置を設定済みの配置。
     * @param fromFallbackLeft 代替配置の左端。0以下では通常位置を維持する。
     */
    static void calculatePanel(ElliotPanelLayout &fromLayout, const ElliotPanelData &fromData,
            const int fromSelectedIndex, const bool fromExpanded, const bool fromStatisticsExpanded,
            const int fromChartWidth, const int fromChartHeight, const int fromFallbackLeft,
            const int fromVisibleRows = 8) {
        int rows = MathMin(fromData.rowCount, fromVisibleRows);
        bool selected = fromSelectedIndex >= 0;
        int extraCount = 0;
        bool showParent = false;
        if (selected) {
            extraCount = fromData.frames[fromSelectedIndex].extraCount;
            showParent = fromData.showParentWave && StringLen(fromData.frames[fromSelectedIndex].row.subWave) > 0;
        }

        fromLayout.calculate(rows, selected, extraCount, fromExpanded,
            true, showParent, true, fromStatisticsExpanded);
        if (!fromExpanded || fromLayout.showDetails || !selected || fromFallbackLeft <= 0) {
            return;
        }

        ElliotPanelLayout sideLayout;
        if (!sideLayout.setChartSize(fromChartWidth, fromChartHeight, fromLayout.panelTop, fromFallbackLeft, fromLayout.compact)) {
            return;
        }

        sideLayout.calculate(rows, true, extraCount, true,
            true, showParent, true, fromStatisticsExpanded);
        if (sideLayout.showDetails && (!fromLayout.showStatistics || sideLayout.showStatistics)) {
            fromLayout = sideLayout;
        }
    }

    /**
     * 行数と展開状態から、表示可否・行高・各領域の配置を計算する。
     *
     * @param fromRowCount 一覧の行数。0から8へ制限する。
     * @param fromHasSelection 選択行が存在する場合true。
     * @param fromExtraCount 選択行の追加指標数。0から8へ制限する。
     * @param fromExpanded 詳細を展開する場合true。
     * @param fromSaved JPY換算欄を追加する場合true。現在・保存の共通パネルではともにtrue。
     * @param fromParentWave 親波と最新点の比較欄を追加する場合true。
     * @param fromStatistics H1統計の開閉欄を設ける場合true。
     * @param fromStatisticsExpanded H1統計を展開する場合true。
     */
    void calculate(const int fromRowCount, const bool fromHasSelection,
            const int fromExtraCount, const bool fromExpanded, const bool fromSaved = false,
            const bool fromParentWave = false, const bool fromStatistics = false,
            const bool fromStatisticsExpanded = false) {
        this.calculateBaseSizes(fromRowCount, fromHasSelection, fromExtraCount, fromSaved, fromParentWave);
        int detailRows = (this.detailCount + this.detailColumns - 1) / this.detailColumns;
        int detailHeight = this.calculateDetailHeight(detailRows, false);
        int listHeight = this.getListHeight();
        int statisticsWanted = this.getStatisticsHeight(fromStatistics, fromStatisticsExpanded);

        if ((fromExpanded && listHeight + detailHeight + statisticsWanted > this.availableHeight)
                || (fromStatisticsExpanded && listHeight + statisticsWanted > this.availableHeight)) {
            this.rowHeight = 20;
            this.detailRowHeight = 18;
            detailHeight = this.calculateDetailHeight(detailRows, true);
            listHeight = this.getListHeight();
        }

        this.resolveStatistics(fromStatistics, fromStatisticsExpanded, listHeight);
        this.resolveVisibility(fromExpanded && fromHasSelection, listHeight + this.statisticsHeight, detailHeight);
        this.calculateRegions(detailRows);
    }

    /**
     * ボタンと履歴移動を上下に分ける場合true。
     */
    bool isHeaderStacked() const { return this.headerHeight > 80; }

    /**
     * 横置きへの切替も含めて確定した配置に幅ボタンの領域を確保する。
     */
    void reserveWidthButton(const bool fromEnabled) {
        if (!fromEnabled || this.panelWidth < 260 || this.widthButtonLeft > 0) {
            return;
        }

        int space = 100;
        this.widthButtonLeft = this.getExpandLeft() - space;
        this.titleWidth -= space;
        if (!this.isHeaderStacked()) {
            this.navigationLeft -= space;
        }
    }

    /**
     * 幅切替の左に表示行ボタンを配置し、一段見出しでは履歴移動も左へ寄せる。
     */
    void reserveSavedRowsButton() {
        if (this.widthButtonLeft <= 0 || this.panelWidth < 360) {
            return;
        }

        int space = 86;
        this.savedRowsButtonLeft = this.widthButtonLeft - space;
        this.titleWidth -= space;
        if (!this.isHeaderStacked()) {
            this.navigationLeft -= space;
        }
    }

    /**
     * 閉じる・展開ボタンの上端を返す。
     */
    int getButtonTop() const { return this.panelTop + 6; }

    /**
     * タイトルの上端を返す。
     */
    int getTitleTop() const { return this.panelTop + 9; }

    /**
     * 展開ボタンの左端を返す。
     */
    int getExpandLeft() const { return this.closeLeft - 86; }

    /**
     * 次・現在へボタンの左端を返す。前ボタンを0とする。
     */
    int getNavigationLeft(const int fromIndex) const { return this.navigationLeft + fromIndex * (this.navigationWidth + 6); }

    /**
     * 空データ・サイズ不足メッセージの上端を返す。
     */
    int getMessageTop() const { return this.tableTop + 6; }

    /**
     * 上下2段の見出しを除いた一覧行の上端を返す。
     */
    int getTableRowTop(const int fromIndex) const { return this.tableTop + this.groupHeaderHeight + (fromIndex + 1) * this.rowHeight; }

    /**
     * 詳細・追加指標の項目左端を返す。
     */
    int getDetailLeft(const int fromIndex) const { return this.contentLeft + (fromIndex % this.detailColumns) * this.detailItemWidth; }

    /**
     * 詳細値・追加指標値の左端を返す。
     */
    int getDetailValueLeft(const int fromIndex) const { return this.getDetailLeft(fromIndex) + 104; }

    /**
     * 詳細値・追加指標値の幅を返す。
     */
    int getDetailValueWidth() const { return this.detailItemWidth - 112; }

    /**
     * 詳細項目の上端を返す。
     */
    int getDetailRowTop(const int fromIndex) const { return this.detailTop + 24 + this.parentComparisonHeight + (fromIndex / this.detailColumns) * this.detailRowHeight; }

    /**
     * 追加指標の上端を返す。
     */
    int getExtraRowTop(const int fromIndex) const { return this.extrasTop + 20 + (fromIndex / this.detailColumns) * this.detailRowHeight; }

    /**
     * 通貨強弱の列左端を返す。
     */
    int getStrengthLeft(const int fromIndex) const { return this.contentLeft + fromIndex * this.strengthItemWidth; }

    /**
     * 通貨強弱の列内で使用できる文字幅を返す。
     */
    int getStrengthTextWidth() const { return this.strengthItemWidth - 6; }

    /**
     * 通貨強弱の取得状態の上端を返す。
     */
    int getStrengthStatusTop() const { return this.strengthTop + 24; }

    /**
     * 通貨強弱の列見出しの上端を返す。
     */
    int getStrengthHeaderTop() const { return this.strengthTop + 20; }

    /**
     * 通貨強弱の長中期・中短期の行上端を返す。
     */
    int getStrengthRowTop(const int fromIndex) const { return this.strengthTop + 38 + fromIndex * 18; }

private:
    /**
     * 表示行数と詳細の列数を決め、前回の圧縮状態を標準の行高へ戻す。
     */
    void calculateBaseSizes(const int fromRowCount, const bool fromHasSelection, const int fromExtraCount,
            const bool fromSaved, const bool fromParentWave) {
        this.parentComparisonHeight = 0;
        if (fromParentWave) {
            this.parentComparisonHeight = 48;
        }

        this.detailCount = 12;
        if (fromSaved) {
            this.detailCount = 13;
        }

        this.rowCount = MathMax(0, MathMin(8, fromRowCount));
        this.headerHeight = 80;
        if (this.panelWidth < 760) {
            this.headerHeight = 104;
        }

        this.rowHeight = 24;
        this.groupHeaderHeight = 20;
        this.detailRowHeight = 22;
        this.detailColumns = 3;
        if (this.panelWidth < 828) {
            this.detailColumns = 2;
        }

        this.extraCount = 0;
        if (fromHasSelection) {
            this.extraCount = MathMax(0, MathMin(8, fromExtraCount));
        }
    }

    /**
     * 親波の比較欄と追加指標を含めて、詳細表示に必要な高さを返す。
     */
    int calculateDetailHeight(const int fromDetailRows, const bool fromCompact) const {
        int height = 28 + fromDetailRows * this.detailRowHeight + 82 + this.parentComparisonHeight;
        if (fromCompact) {
            height = 26 + fromDetailRows * this.detailRowHeight + 76 + this.parentComparisonHeight;
        }

        if (this.extraCount > 0) {
            int extraRows = (this.extraCount + this.detailColumns - 1) / this.detailColumns;
            height += 20 + extraRows * this.detailRowHeight;
        }

        return height;
    }

    /**
     * 現在の行高で見出し・時間足一覧・余白に必要な高さを返す。
     */
    int getListHeight() const {
        return this.headerHeight + this.groupHeaderHeight + (this.rowCount + 1) * this.rowHeight + 26;
    }

    /**
     * 統計欄の非表示・見出しのみ・展開時に必要な高さを返す。
     */
    int getStatisticsHeight(const bool fromStatistics, const bool fromExpanded) const {
        if (!fromStatistics) {
            return 0;
        }

        if (fromExpanded) {
            return 230;
        }

        return 28;
    }

    /**
     * 一覧と展開した統計欄が収まる場合だけ統計の明細を表示する。
     */
    void resolveStatistics(const bool fromStatistics, const bool fromExpanded, const int fromListHeight) {
        this.showStatistics = fromStatistics && fromExpanded && this.panelWidth >= 640
            && fromListHeight + this.getStatisticsHeight(true, true) <= this.availableHeight;
        this.statisticsHeight = this.getStatisticsHeight(fromStatistics, this.showStatistics);
    }

    /**
     * 統計欄を含む一覧の高さから詳細の表示可否、パネル全高、一覧の表示可否を決める。
     */
    void resolveVisibility(const bool fromShowDetails, const int fromListHeight, const int fromDetailHeight) {
        this.showDetails = fromShowDetails
            && fromListHeight + fromDetailHeight <= this.availableHeight && this.panelWidth >= 640;
        int desiredHeight = fromListHeight;
        if (this.showDetails) {
            desiredHeight += fromDetailHeight;
        }

        this.panelHeight = MathMin(this.availableHeight, MathMax(140, desiredHeight));
        int requiredListHeight = this.headerHeight + this.groupHeaderHeight + (this.rowCount + 1) * this.rowHeight
            + 24 + this.statisticsHeight;
        this.showTable = this.rowCount > 0 && this.panelWidth >= 640 && requiredListHeight <= this.panelHeight;
    }

    /**
     * 表示領域の確定後に各欄の座標と列幅を求める。
     */
    void calculateRegions(const int fromDetailRows) {
        this.contentLeft = this.panelLeft + 12;
        this.contentWidth = this.panelWidth - 24;
        this.tableTop = this.panelTop + this.headerHeight;
        this.statisticsTop = this.tableTop + this.groupHeaderHeight + (this.rowCount + 1) * this.rowHeight + 8;
        this.detailTop = this.statisticsTop + this.statisticsHeight;
        this.strengthTop = this.detailTop + 24 + this.parentComparisonHeight + fromDetailRows * this.detailRowHeight;
        this.extrasTop = this.strengthTop + 76;
        this.hintTop = this.panelTop + this.panelHeight - 20;
        this.detailItemWidth = this.contentWidth / this.detailColumns;
        this.strengthItemWidth = MathMin(620, this.contentWidth) / 5;

        this.calculateHeader();
        this.calculateTable();
    }

    /**
     * 幅に応じてタイトル・操作ボタン・日時を一段または二段へ配置する。
     */
    void calculateHeader() {
        this.widthButtonLeft = 0;
        this.savedRowsButtonLeft = 0;
        this.navigationTop = this.panelTop + 6;
        this.titleWidth = this.panelWidth - 390;
        this.timeTop = this.panelTop + 32;
        this.metadataTop = this.panelTop + 58;
        this.closeLeft = this.panelLeft + this.panelWidth - 34;
        this.navigationLeft = this.closeLeft - 86 - 230;
        if (this.isHeaderStacked()) {
            this.titleWidth = this.panelWidth - 140;
            this.navigationTop = this.panelTop + 32;
            this.timeTop = this.panelTop + 60;
            this.metadataTop = this.panelTop + 82;
            this.navigationLeft = this.panelLeft + 12;
        }

        this.navigationWidth = MathMax(20, MathMin(60, (this.panelWidth - 114) / 2));
    }

    /**
     * 時間足32px・売買48pxとし、値動きを除いたGMMA・Elliotの列幅を決定する。
     */
    void calculateTable() {
        this.splitElliot = this.compact || this.panelWidth >= ElliotPanelColumnLayout::maximumWidth(false);
        this.tableFontSize = 11;
        if (this.rowHeight < 24) {
            this.tableFontSize = 10;
        }

        ElliotPanelColumnLayout::calculate(this.contentWidth, this.compact, this.columnXs, this.columnWidths,
            this.gmmaColumnXs, this.gmmaColumnWidths, this.parentColumnXs, this.parentColumnWidths);
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_LAYOUT_MQH
