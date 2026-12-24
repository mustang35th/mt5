//+------------------------------------------------------------------+
//|                                     ElliotParentCellRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_CELL_RENDERER_MQH
#define MSTNG_ELLIOT_PARENT_CELL_RENDERER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 親波列とグループ見出しを描画する。
 */
class ElliotParentCellRenderer {
public:
    /**
     * Elliotの右隣へ親波の方向・波番号、F/FE、値幅を独立したグループとして描画する。
     */
    static bool drawParentCells(const long fromChartId, const string fromPrefix,
            const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette,
            const ElliotTableLayout &fromLayout, const bool fromHeader) {
        int groupHeight = 0;
        if (fromHeader) {
            groupHeight = MathMax(0, fromLayout.groupHeaderHeight);
        }

        string keys[] = {"Wave", "Fibonacci", "Pips"};
        string labels[] = {"方向/波", "F/FE", "値幅"};
        bool success = true;
        for (int i = 0; i < 3; i++) {
            if (fromLayout.parentColumnWidths[i] <= 0) {
                continue;
            }

            string text = labels[i];
            string tooltip = "同じ時間足で副次波を含む親波。上位足ではありません。値幅は通常のpipsです。";
            color textColor = fromLayout.headerColor;
            if (!fromHeader) {
                text = ElliotTableFormatter::parentGroupText(fromRow, i);
                tooltip = fromLayout.parentTooltip;
                textColor = fromPalette.neutralColor;
                if (fromRow.hasParentWave && StringLen(fromRow.subWave) > 0) {
                    if (fromRow.parentIsUptrend == 1) {
                        textColor = fromPalette.upColor;
                    } else if (fromRow.parentIsUptrend == 0) {
                        textColor = fromPalette.downColor;
                    }
                }
            }

            if (!fromHeader && i == 2 && StringLen(fromRow.parentRangeWarningText) > 0) {
                textColor = clrYellow;
                tooltip = fromRow.parentRangeWarningText + "\n" + tooltip;
            }

            int positionX = fromLayout.originX + fromLayout.parentColumnXs[i];
            int width = fromLayout.parentColumnWidths[i];
            int fontSize = fromLayout.columnFontSizes[4];
            if (fromHeader && i == 0) {
                fontSize = 9;
            }

            bool drawn = ElliotTableCellRenderer::drawCell(fromChartId, fromPrefix + "Parent" + keys[i],
                fromLayout, fromHeader, text, textColor, tooltip, positionX, width,
                groupHeight, fontSize, width - 2 * fromLayout.paddingX);
            success = drawn && success;
            if (fromLayout.showSeparators || groupHeight > 0) {
                drawn = ElliotTableCellRenderer::drawSeparator(fromChartId, fromPrefix + "ParentLine" + IntegerToString(i),
                    fromLayout, positionX, groupHeight, i == 0);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            int width = fromLayout.parentColumnXs[2] + fromLayout.parentColumnWidths[2]
                - fromLayout.parentColumnXs[0];
            bool drawn = ElliotTableCellRenderer::drawGroupHeader(fromChartId, fromPrefix + "GroupParent", "親波",
                fromLayout.originX + fromLayout.parentColumnXs[0], width, fromLayout);
            success = drawn && success;
        }

        return success;
    }
};

#endif // MSTNG_ELLIOT_PARENT_CELL_RENDERER_MQH
