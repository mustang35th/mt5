//+------------------------------------------------------------------+
//|                                              DrawElliotTable.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableCellRenderer.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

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
                bool drawn = drawElliotCells(fromChartId, fromPrefix, fromRow, fromDigits,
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
                tooltip = fromLayout.tooltips[i];
                if (tooltip == "" && fromLayout.clipText) {
                    tooltip = shorten(text, 159);
                }
                if (i == 4 && fromLayout.showParentWave && StringLen(fromRow.subWave) > 0) {
                    text = "親 " + ElliotTableFormatter::parentRatioText(fromRow) + " / " + text;
                    tooltip = ElliotTableFormatter::parentTooltip(fromRow, fromDigits) + "\n最新点 " + text;
                }
                if (i == 4 && fromLayout.showJpyPips) {
                    text += " JPY:" + jpyCellText(fromLayout);
                    tooltip = tooltip + "\n" + text + "\n" + fromLayout.jpyPipsTooltip;
                }
                if (i == 4 && StringLen(fromRow.parentRangeWarningText) > 0) {
                    textColor = clrYellow;
                    tooltip = fromRow.parentRangeWarningText + "\n" + tooltip;
                }
                if (i == 4 && StringLen(fromRow.subWaveWarningText) > 0) {
                    textColor = clrOrange;
                    tooltip = fromRow.subWaveWarningText + "\n" + tooltip;
                }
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
            bool drawn = drawGmmaCells(fromChartId, fromPrefix, fromRow, fromPalette, fromLayout, fromHeader);
            success = drawn && success;
        }

        if (fromLayout.showParentGroup) {
            bool drawn = drawParentCells(fromChartId, fromPrefix, fromRow, fromPalette, fromLayout, fromHeader);
            success = drawn && success;
        }

        return success;
    }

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
        string descriptions[] = {"GMMA Trend：EMA30・EMA60の傾きが同方向に続いた本数。正：両方上昇／負：両方下降。",
            "GMMA Cross：EMA30・EMA60の交差後の継続本数（上下関係の切替足を1本目）。正：EMA30 >= EMA60／負：EMA30 < EMA60。取得範囲内に交差がなければ集計上限まで。"};
        for (int i = 0; i < 2; i++) {
            string text = labels[i];
            string tooltip = descriptions[i];
            color textColor = fromLayout.headerColor;
            if (!fromHeader) {
                text = ElliotTableFormatter::gmmaCellText(fromRow, i);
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

    /**
     * Elliot列を10セルで描画し、現在・保存パネルでは値幅の次にJPY換算を追加する。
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
            string tooltip = ElliotTableFormatter::elliotColumnTooltip(column);
            color textColor = fromLayout.headerColor;
            if (!fromHeader) {
                textColor = ElliotTableFormatter::cellColor(fromRow, 4, fromPalette);
                if (column == ELLIOT_COL_PARENT_FIBONACCI) {
                    text = "";
                    tooltip = "";
                    if (StringLen(fromRow.subWave) > 0) {
                        text = ElliotTableFormatter::parentRatioText(fromRow);
                        tooltip = ElliotTableFormatter::parentTooltip(fromRow, fromDigits);
                    }
                } else if (column == ELLIOT_COL_JPY_PIPS) {
                    text = jpyCellText(fromLayout);
                    tooltip = fromLayout.jpyPipsTooltip;
                } else {
                    text = ElliotTableFormatter::elliotCellText(fromRow, column, fromDigits);
                    tooltip = ElliotTableFormatter::elliotCellTooltip(fromRow, column, fromDigits);
                }
            }

            if (fromLayout.compactWave && column == ELLIOT_COL_MAIN) {
                if (fromHeader) {
                    text = "波動";
                    tooltip = "方向・主波・副次波 / ○ 確定 / △ 未確定 / ★ 補完";
                } else {
                    text = ElliotTableFormatter::compactWaveText(fromRow);
                    tooltip = ElliotTableFormatter::compactWaveTooltip(fromRow, fromDigits);
                    if (StringLen(fromRow.subWaveWarningText) > 0) {
                        textColor = clrOrange;
                        tooltip = fromRow.subWaveWarningText + "\n" + tooltip;
                    }
                }
            }
            if (!fromHeader && fromLayout.compactWave && column == ELLIOT_COL_PIPS) {
                tooltip += "\n円換算 " + jpyCellText(fromLayout) + "\n" + fromLayout.jpyPipsTooltip;
            }

            if (!fromHeader && column == ELLIOT_COL_PIPS && StringLen(fromRow.subWave) == 0
                    && StringLen(fromRow.parentRangeWarningText) > 0) {
                textColor = clrYellow;
                tooltip = fromRow.parentRangeWarningText + "\n" + tooltip;
            }

            if (!fromHeader && column == ELLIOT_COL_SUB && StringLen(fromRow.subWaveWarningText) > 0) {
                textColor = clrOrange;
                tooltip = fromRow.subWaveWarningText;
            }

            if (!fromHeader && (column == ELLIOT_COL_PIPS || column == ELLIOT_COL_JPY_PIPS)
                    && fromRow.rangeWarningText != "") {
                tooltip += "\n" + fromRow.rangeWarningText;
                if (fromRow.rangeWarning) {
                    textColor = clrYellow;
                }
            }

            bool drawn = ElliotTableCellRenderer::drawCell(fromChartId, key,
                fromLayout, fromHeader, text, textColor, tooltip, positionX, right - left,
                groupHeight + fromLayout.columnYOffsets[4], fromLayout.columnFontSizes[4], right - left - 2 * fromLayout.paddingX);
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

    /**
     * 保存パネルの換算値を一覧用のp表記へ短縮する。欠損記号はそのまま残す。
     */
    static string jpyCellText(const ElliotTableLayout &fromLayout) {
        int suffix = StringFind(fromLayout.jpyPipsText, " pips");
        if (suffix >= 0) {
            return StringSubstr(fromLayout.jpyPipsText, 0, suffix) + "p";
        }

        return fromLayout.jpyPipsText;
    }

    /**
     * ツールチップと幅計測失敗時の文字数上限を適用する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (StringLen(fromText) <= fromLimit) {
            return fromText;
        }
        if (fromLimit <= 1) {
            return "…";
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }
};

#endif // MSTNG_DRAW_ELLIOT_TABLE_MQH
