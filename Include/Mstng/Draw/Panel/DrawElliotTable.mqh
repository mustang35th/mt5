//+------------------------------------------------------------------+
//|                                              DrawElliotTable.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_MQH

#include <Mstng\Draw\Panel\Table\ElliotGmmaCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotParentCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableTooltipFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotWaveCellRenderer.mqh>

/**
 * ライブ表と保存パネルの共通5列を、指定された配置と配色で描画する。
 * 分析・DB参照・選択状態を持たず、呼び出し側のオブジェクト接頭辞だけを使用する。
 */
class DrawElliotTable {
public:
    /**
     * 共通の列名を指定配置で描画する。
     */
    static bool drawHeader(const long fromChartId, const string fromPrefix,
            const ElliotTableLayout &fromLayout) {
        ElliotTableRowData row;
        row.clear();
        ElliotTablePalette palette;

        return drawCells(fromChartId, fromPrefix, row, 0, palette, fromLayout, true);
    }

    /**
     * 一時間足のセル・背景・区切りを描画する。
     */
    static bool drawRow(const long fromChartId, const string fromPrefix,
            const ElliotTableRowData &fromRow, const int fromDigits,
            const ElliotTablePalette &fromPalette, const ElliotTableLayout &fromLayout) {
        return drawCells(fromChartId, fromPrefix, fromRow, fromDigits, fromPalette, fromLayout, false);
    }

    /**
     * 実際のフォント幅で省略し、同じ条件の計測・省略結果を再利用する。
     */
    static string fitText(const string fromText, const int fromWidth,
            const string fromFontFace, const int fromSize) {
        return ElliotTableCellRenderer::fitText(fromText, fromWidth, fromFontFace, fromSize);
    }

private:
    /**
     * 見出しとデータ行に共通の配置・オブジェクト生成を行う。
     */
    static bool drawCells(const long fromChartId, const string fromPrefix,
            const ElliotTableRowData &fromRow, const int fromDigits,
            const ElliotTablePalette &fromPalette, const ElliotTableLayout &fromLayout,
            const bool fromHeader) {
        int right = 0;
        int lastColumn = -1;
        for (int i = 0; i < 5; i++) {
            if (fromLayout.columnVisible[i]) {
                right = MathMax(right, fromLayout.columnXs[i] + fromLayout.columnWidths[i]);
                lastColumn = i;
            }
        }

        if (fromLayout.showGmma) {
            for (int i = 0; i < 2; i++) {
                right = MathMax(right, fromLayout.gmmaColumnXs[i] + fromLayout.gmmaColumnWidths[i]);
            }
        }

        if (fromLayout.showParentGroup) {
            for (int i = 0; i < 3; i++) {
                right = MathMax(right, fromLayout.parentColumnXs[i] + fromLayout.parentColumnWidths[i]);
            }
        }

        int groupHeight = 0;
        if (fromHeader) {
            groupHeight = MathMax(0, fromLayout.groupHeaderHeight);
        }

        int height = fromLayout.rowHeight + groupHeight;
        bool showSeparators = fromLayout.showSeparators || groupHeight > 0;
        bool success = true;
        if (fromLayout.showBackground && right > 0) {
            success = ElliotTableCellRenderer::drawRectangle(fromChartId, fromPrefix + "Background", fromLayout.originX,
                fromLayout.originY, right, height, fromLayout.backgroundColor,
                fromLayout.backgroundZOrder, fromLayout.objects, true);
        }

        for (int i = 0; i < 5; i++) {
            if (!fromLayout.columnVisible[i]) {
                continue;
            }

            if (i == 4 && fromLayout.splitElliot) {
                bool drawn = ElliotWaveCellRenderer::drawElliotCells(fromChartId, fromPrefix, fromRow, fromDigits,
                    fromPalette, fromLayout, fromHeader);
                success = drawn && success;

                continue;
            }

            string text = ElliotTableFormatter::columnName(i);
            color textColor = fromLayout.headerColor;
            string tooltip = ElliotTableFormatter::columnTooltip(i);
            int textWidth = fromLayout.columnWidths[i] - 2 * fromLayout.paddingX;
            if (fromHeader && i == 0 && fromLayout.timeFrameHeader != "") {
                text = fromLayout.timeFrameHeader;
                // 中央寄せの短縮見出しは左右2pxを残す。
                textWidth = fromLayout.columnWidths[i] - 2 * MathMin(2, fromLayout.paddingX);
            }

            if (!fromHeader) {
                text = ElliotTableFormatter::cellText(fromRow, i, fromDigits);
                textColor = ElliotTableFormatter::cellColor(fromRow, i, fromPalette);
                if (i == 0 && fromLayout.timeFrameColor != clrNONE) {
                    textColor = fromLayout.timeFrameColor;
                }

                tooltip = ElliotTableTooltipFormatter::columnTooltipText(fromRow, fromDigits, fromLayout, i, text, textColor);
            }

            bool drawn = ElliotTableCellRenderer::drawCell(fromChartId, fromPrefix + ElliotTableFormatter::columnKey(i),
                fromLayout, fromHeader, text, textColor, tooltip, fromLayout.originX + fromLayout.columnXs[i], fromLayout.columnWidths[i],
                fromLayout.columnYOffsets[i] + groupHeight / 2, fromLayout.columnFontSizes[i], textWidth);
            success = drawn && success;
            if (showSeparators && i != lastColumn) {
                drawn = ElliotTableCellRenderer::drawSeparator(fromChartId, fromPrefix + "Line" + IntegerToString(i),
                    fromLayout, fromLayout.originX + fromLayout.columnXs[i] + fromLayout.columnWidths[i], groupHeight, true);
                success = drawn && success;
            }
        }

        if (fromLayout.showGmma) {
            bool drawn = ElliotGmmaCellRenderer::drawGmmaCells(fromChartId, fromPrefix, fromRow, fromPalette, fromLayout, fromHeader);
            success = drawn && success;
        }

        if (fromLayout.showParentGroup) {
            bool drawn = ElliotParentCellRenderer::drawParentCells(fromChartId, fromPrefix, fromRow, fromPalette, fromLayout, fromHeader);
            success = drawn && success;
        }

        return success;
    }
};

#endif // MSTNG_DRAW_ELLIOT_TABLE_MQH
