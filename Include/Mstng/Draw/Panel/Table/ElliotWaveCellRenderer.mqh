//+------------------------------------------------------------------+
//|                                       ElliotWaveCellRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_CELL_RENDERER_MQH
#define MSTNG_ELLIOT_WAVE_CELL_RENDERER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableTooltipFormatter.mqh>

/**
 * 分割した波動列とグループ見出しを描画する。
 */
class ElliotWaveCellRenderer {
public:
    /**
     * 通常・コンパクト表示の列定義に沿って値幅やJPY換算を描画する。
     * 項目ごとの値と説明は、連結文字列ではなく共通データから取得する。
     */
    static bool drawElliotCells(const long fromChartId, const string fromPrefix,
            const ElliotTableRowData &fromRow, const int fromDigits,
            const ElliotTablePalette &fromPalette, const ElliotTableLayout &fromLayout,
            const bool fromHeader) {
        int columns[ELLIOT_COL_COUNT];
        int widths[ELLIOT_COL_COUNT];
        int columnCount = ElliotTableColumnDefinition::prepare(fromLayout.showGmma,
            fromLayout.showParentWave, fromLayout.showJpyPips, columns, widths, fromLayout.compactWave);
        int totalWidth = 0;
        for (int i = 0; i < columnCount; i++) {
            totalWidth += widths[columns[i]];
        }

        int groupHeight = 0;
        if (fromHeader) {
            groupHeight = MathMax(0, fromLayout.groupHeaderHeight);
        }

        bool showSeparators = fromLayout.showSeparators || groupHeight > 0;
        int position = 0;
        bool success = true;
        for (int i = 0; i < columnCount; i++) {
            int column = columns[i];
            int left = fromLayout.columnWidths[4] * position / totalWidth;
            position += widths[column];
            int right = fromLayout.columnWidths[4] * position / totalWidth;
            int positionX = fromLayout.originX + fromLayout.columnXs[4] + left;
            string key = fromPrefix + "Elliot" + ElliotTableFormatter::elliotColumnKey(column);
            string text = ElliotTableFormatter::elliotColumnName(column);
            color textColor = fromLayout.headerColor;
            if (!fromHeader) {
                textColor = ElliotTableFormatter::cellColor(fromRow, 4, fromPalette);
            }

            string tooltip = ElliotTableTooltipFormatter::waveTooltipText(fromRow, fromDigits,
                fromLayout, column, fromHeader, text, textColor);

            bool drawn;
            if (!fromHeader && fromLayout.compactWave && column == ELLIOT_COL_MAIN
                    && fromRow.hasData && fromRow.isConfirmed == 0) {
                drawn = ElliotTableCellRenderer::drawPendingWave(fromChartId, key, fromLayout,
                    text, fromRow.isAdded == 1, textColor, tooltip, positionX, right - left);
            } else {
                drawn = ElliotTableCellRenderer::drawCell(fromChartId, key,
                    fromLayout, fromHeader, text, textColor, tooltip, positionX, right - left,
                    groupHeight + fromLayout.columnYOffsets[4], fromLayout.columnFontSizes[4], right - left - 2 * fromLayout.paddingX);
            }

            success = drawn && success;
            if (showSeparators && i < columnCount - 1) {
                drawn = ElliotTableCellRenderer::drawSeparator(fromChartId, fromPrefix + "ElliotLine" + IntegerToString(i),
                    fromLayout, positionX + right - left, groupHeight, false);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            bool drawn = ElliotTableCellRenderer::drawGroupHeader(fromChartId, fromPrefix + "GroupElliot", "Elliot",
                fromLayout.originX + fromLayout.columnXs[4], fromLayout.columnWidths[4], fromLayout);
            success = drawn && success;
        }

        return success;
    }
};

#endif // MSTNG_ELLIOT_WAVE_CELL_RENDERER_MQH
