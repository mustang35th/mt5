//+------------------------------------------------------------------+
//|                                         ElliotPanelTableView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_TABLE_VIEW_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_TABLE_VIEW_MQH

#include <Mstng\Draw\Panel\DrawElliotTable.mqh>
#include <Mstng\Draw\Panel\ElliotPanelContent.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelRowAppearance.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 波動パネルの時間足一覧を描画する。列配置・選択色・補正表示と各行の説明を扱う。
 */
class ElliotPanelTableView {
public:
    /**
     * 同じ表で補正を切り替える1回だけ、変更のない行の再利用を許可する。
     */
    void allowRowReuse(const bool fromEnabled) {
        this.reuseRows = fromEnabled;
    }

    /**
     * 2段見出しと全行を描画し、途中の描画失敗をパネル全体へ引き継ぐ。
     */
    void drawTable(const long fromChartId, const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements, const int fromSelectedTimeFrame,
            const bool fromHasComparison, const ElliotPanelComparisonData &fromComparison,
            const bool fromShowCorrected) {
        ElliotTableLayout layout;
        this.prepareLayout(fromLayout, fromElements, layout);
        bool drawn = this.drawHeader(fromChartId, fromElements.objectPrefix, fromLayout.tableFontSize, layout);
        fromElements.drawingSucceeded = drawn && fromElements.drawingSucceeded;

        bool retain = this.reuseRows && fromHasComparison && this.lastLeft == layout.originX
            && this.lastTop == layout.originY && this.lastWidth == fromLayout.contentWidth
            && this.lastRows == fromLayout.rowCount && this.lastSelected == fromSelectedTimeFrame;
        this.lastLeft = layout.originX;
        this.lastTop = layout.originY;
        this.lastWidth = fromLayout.contentWidth;
        this.lastRows = fromLayout.rowCount;
        this.lastSelected = fromSelectedTimeFrame;
        this.reuseRows = false;
        layout.showSeparators = true;
        for (int i = 0; i < fromLayout.rowCount; i++) {
            int timeFrame = fromData.frames[i].timeFrame;
            string rowPrefix = ElliotPanelObjectName::rowPrefix(fromElements.objectPrefix, timeFrame);
            if (retain && ElliotPanelContent::sameUnaffectedRow(fromComparison, i)
                    && fromElements.objects.retainPanelRow(rowPrefix)) {
                DrawWorkload::recordCheck(panelRowRetained);
                continue;
            }

            bool selected = timeFrame == fromSelectedTimeFrame;
            layout.originY = fromLayout.getTableRowTop(i);
            ElliotPanelRowAppearance::apply(fromData, i, selected, fromHasComparison, fromComparison,
                fromShowCorrected, layout);
            layout.jpyPipsText = fromData.frames[i].jpyPipsText;
            layout.jpyPipsTooltip = fromData.frames[i].jpyPipsTooltip;
            layout.parentTooltip = this.buildParentTooltip(fromData.frames[i].row, fromData.digits);

            drawn = DrawElliotTable::drawRow(fromChartId, rowPrefix, fromData.frames[i].row,
                fromData.digits, fromData.palette, layout);
            fromElements.drawingSucceeded = drawn && fromElements.drawingSucceeded;
        }
    }

private:
    /** 補正切替による行の再利用可否。 */
    bool reuseRows;

    /** 前回の一覧の左端。 */
    int lastLeft;

    /** 前回の一覧の上端。 */
    int lastTop;

    /** 前回の一覧の幅。 */
    int lastWidth;

    /** 前回の一覧の行数。 */
    int lastRows;

    /** 前回の選択時間足。 */
    int lastSelected;

    /**
     * パネルの配置を共通表の列幅・座標・書式に反映する。
     */
    void prepareLayout(const ElliotPanelLayout &fromLayout, const ElliotPanelElements &fromElements,
            ElliotTableLayout &fromTable) {
        fromTable.objects = fromElements.objects;
        fromTable.originX = fromLayout.contentLeft;
        fromTable.originY = fromLayout.tableTop;
        fromTable.paddingX = 3;
        fromTable.paddingY = 3;
        fromTable.rowHeight = fromLayout.rowHeight;
        fromTable.showBackground = true;
        fromTable.showSeparators = false;
        fromTable.clipText = true;
        fromTable.compactWave = fromLayout.compact;
        fromTable.splitElliot = fromLayout.splitElliot;
        fromTable.columnVisible[3] = false;
        fromTable.timeFrameHeader = "時間";
        fromTable.showJpyPips = true;
        fromTable.showParentWave = false;
        fromTable.showParentGroup = true;
        for (int i = 0; i < 3; i++) {
            fromTable.parentColumnXs[i] = fromLayout.parentColumnXs[i];
            fromTable.parentColumnWidths[i] = fromLayout.parentColumnWidths[i];
        }

        fromTable.showGmma = true;
        fromTable.groupHeaderHeight = fromLayout.groupHeaderHeight;
        fromTable.headerColor = clrWhiteSmoke;
        fromTable.backgroundColor = C'38,47,62';
        fromTable.backgroundZOrder = 31;
        fromTable.textZOrder = 32;
        for (int i = 0; i < 5; i++) {
            fromTable.columnXs[i] = fromLayout.columnXs[i];
            fromTable.columnWidths[i] = fromLayout.columnWidths[i];
            fromTable.columnFontSizes[i] = fromLayout.tableFontSize;
        }

        // 32px内に「時間」の見出しとMN1を収める。
        fromTable.columnFontSizes[0] = 10;

        for (int i = 0; i < 2; i++) {
            fromTable.gmmaColumnXs[i] = fromLayout.gmmaColumnXs[i];
            fromTable.gmmaColumnWidths[i] = fromLayout.gmmaColumnWidths[i];
        }
    }

    /**
     * EMA200の見出しだけ9ptにし、行描画前に文字サイズを戻す。
     */
    bool drawHeader(const long fromChartId, const string fromPrefix, const int fromFontSize,
            ElliotTableLayout &fromTable) {
        fromTable.columnFontSizes[2] = 9;
        bool drawn = DrawElliotTable::drawHeader(fromChartId, fromPrefix + "Header", fromTable);
        fromTable.columnFontSizes[2] = fromFontSize;

        return drawn;
    }

    /**
     * 副次波に親波がある場合だけ起点・終点のサーバー時刻を付ける。
     */
    string buildParentTooltip(const ElliotTableRowData &fromRow, const int fromDigits) {
        if (fromRow.hasParentWave && StringLen(fromRow.subWave) > 0) {
            return ElliotTableFormatter::parentTooltip(fromRow, fromDigits)
                + "\n起点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromRow.parentStartTime)
                + "\n終点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromRow.parentEndTime);
        }

        return "同じ時間足の親波：" + ElliotTableFormatter::parentGroupText(fromRow, 0);
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_TABLE_VIEW_MQH
