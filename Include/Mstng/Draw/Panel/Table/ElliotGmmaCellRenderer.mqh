//+------------------------------------------------------------------+
//|                                       ElliotGmmaCellRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_GMMA_CELL_RENDERER_MQH
#define MSTNG_ELLIOT_GMMA_CELL_RENDERER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * GMMA列とグループ見出しを描画する。
 */
class ElliotGmmaCellRenderer {
public:
    /**
     * GMMAの独立したTrend・Cross列と、必要に応じて上段グループ名を描画する。
     */
    static bool drawGmmaCells(const long fromChartId, const string fromPrefix,
            const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette,
            const ElliotTableLayout &fromLayout, const bool fromHeader) {
        int groupHeight = 0;
        if (fromHeader) {
            groupHeight = MathMax(0, fromLayout.groupHeaderHeight);
        }

        bool showSeparators = fromLayout.showSeparators || groupHeight > 0;
        bool success = true;
        string names[] = {"Trend", "Cross"};
        string labels[] = {"傾き", "交差後"};
        if (fromLayout.compactWave) {
            labels[1] = "交差";
        }

        string descriptions[] = {"GMMA Trend：EMA30・EMA60の傾きが同方向に続いた本数。正：両方上昇／負：両方下降。",
            "GMMA Cross：EMA30・EMA60の交差後の継続本数（上下関係の切替足を1本目）。正：EMA30 >= EMA60／負：EMA30 < EMA60。取得範囲内に交差がなければ集計上限まで。"};
        for (int i = 0; i < 2; i++) {
            string text = labels[i];
            string tooltip = descriptions[i];
            color textColor = fromLayout.headerColor;
            if (!fromHeader) {
                text = ElliotTableFormatter::gmmaCellText(fromRow, i, fromLayout.compactWave);
                tooltip = ElliotTableFormatter::gmmaCellTooltip(fromRow, i);
                textColor = ElliotTableFormatter::gmmaCellColor(fromRow, i, fromPalette);
            }

            bool drawn = ElliotTableCellRenderer::drawCell(fromChartId, fromPrefix + "Gmma" + names[i],
                fromLayout, fromHeader, text, textColor, tooltip, fromLayout.originX + fromLayout.gmmaColumnXs[i], fromLayout.gmmaColumnWidths[i],
                groupHeight, fromLayout.columnFontSizes[4], fromLayout.gmmaColumnWidths[i] - 2 * fromLayout.paddingX);
            success = drawn && success;
            if (showSeparators) {
                drawn = ElliotTableCellRenderer::drawSeparator(fromChartId, fromPrefix + "GmmaLine" + IntegerToString(i),
                    fromLayout, fromLayout.originX + fromLayout.gmmaColumnXs[i] + fromLayout.gmmaColumnWidths[i], groupHeight, i != 0);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            int left = MathMin(fromLayout.gmmaColumnXs[0], fromLayout.gmmaColumnXs[1]);
            int right = MathMax(fromLayout.gmmaColumnXs[0] + fromLayout.gmmaColumnWidths[0],
                fromLayout.gmmaColumnXs[1] + fromLayout.gmmaColumnWidths[1]);
            bool drawn = ElliotTableCellRenderer::drawGroupHeader(fromChartId, fromPrefix + "GroupGmma", "GMMA",
                fromLayout.originX + left, right - left, fromLayout);
            success = drawn && success;
        }

        return success;
    }
};

#endif // MSTNG_ELLIOT_GMMA_CELL_RENDERER_MQH
