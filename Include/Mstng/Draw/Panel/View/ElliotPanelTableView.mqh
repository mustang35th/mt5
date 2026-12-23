//+------------------------------------------------------------------+
//|                                         ElliotPanelTableView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_TABLE_VIEW_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_TABLE_VIEW_MQH

#include <Mstng\Draw\Panel\DrawElliotTable.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 波動パネルの時間足一覧を描画する。列配置・選択色・補正表示と各行の説明を扱う。
 */
class ElliotPanelTableView {
public:
    /**
     * 2段見出しと全行を描画し、途中の描画失敗をパネル全体へ引き継ぐ。
     */
    void drawTable(const long fromChartId, const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements, const int fromSelectedTimeFrame,
            const bool fromHasSavedComparison, const ElliotPanelComparisonData &fromSaved) {
        ElliotTableLayout layout;
        this.prepareLayout(fromLayout, fromElements, layout);
        bool drawn = this.drawHeader(fromChartId, fromElements.objectPrefix, fromLayout.tableFontSize, layout);
        fromElements.drawingSucceeded = drawn && fromElements.drawingSucceeded;

        layout.showSeparators = true;
        for (int i = 0; i < fromLayout.rowCount; i++) {
            int timeFrame = fromData.frames[i].timeFrame;
            bool selected = timeFrame == fromSelectedTimeFrame;
            bool corrected = fromHasSavedComparison && fromSaved.available
                && (timeFrame == fromSaved.correctionTimeFrame || timeFrame == fromSaved.secondCorrectionTimeFrame);
            layout.originY = fromLayout.getTableRowTop(i);
            layout.backgroundColor = this.resolveRowColor(i, selected, corrected);
            layout.tooltips[0] = this.buildMovementTooltip(fromData.frames[i], fromData.digits, corrected, fromSaved.reason);
            layout.jpyPipsText = fromData.frames[i].jpyPipsText;
            layout.jpyPipsTooltip = fromData.frames[i].jpyPipsTooltip;
            layout.parentTooltip = this.buildParentTooltip(fromData.frames[i].row, fromData.digits);

            string rowPrefix = ElliotPanelObjectName::rowPrefix(fromElements.objectPrefix, timeFrame);
            drawn = DrawElliotTable::drawRow(fromChartId, rowPrefix, fromData.frames[i].row,
                fromData.digits, fromData.palette, layout);
            fromElements.drawingSucceeded = drawn && fromElements.drawingSucceeded;
        }
    }

private:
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
     * 補正対象には専用の通常色と選択色を使い、それ以外は選択色または交互色を返す。
     */
    color resolveRowColor(const int fromIndex, const bool fromSelected, const bool fromCorrected) {
        if (fromCorrected) {
            if (fromSelected) {
                return C'99,73,29';
            }

            return C'77,57,22';
        }

        if (fromSelected) {
            return C'42,59,83';
        }

        if (fromIndex % 2 == 1) {
            return C'31,38,49';
        }

        return C'25,31,41';
    }

    /**
     * 時間足の説明に値動きと、補正対象行だけ補正理由を加える。
     */
    string buildMovementTooltip(const ElliotPanelFrame &fromFrame, const int fromDigits,
            const bool fromCorrected, const string fromReason) {
        string text = "時間足：" + fromFrame.row.timeFrameLabel + "\n値動き："
            + ElliotTableFormatter::cellText(fromFrame.row, 3, fromDigits);
        if (fromFrame.movementTooltip != "") {
            text += "\n" + fromFrame.movementTooltip;
        }
        if (fromCorrected) {
            text += "\n" + fromReason;
        }

        return text;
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
