//+------------------------------------------------------------------+
//|                                              DrawElliotTable.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_MQH

#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawTextFitCache.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableColumnDefinition.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 共通5列の配置を保持し、チャート表と保存パネルの文字サイズ・背景を指定する。
 * 列の横位置はoriginXからの相対位置で、追加列の間隔も呼び出し側から指定できる。
 */
struct ElliotTableLayout {
    /** 表の左端。 */
    int originX;

    /** 行または見出しの上端。 */
    int originY;

    /** 表示フォント。 */
    string fontFace;

    /** 共通5列の相対横位置。 */
    int columnXs[5];

    /** 共通5列の幅。 */
    int columnWidths[5];

    /** 共通5列の文字サイズ。 */
    int columnFontSizes[5];

    /** 時間足見出しの短縮表示。空文字なら従来の見出しを使う。 */
    string timeFrameHeader;

    /** 共通5列の文字の縦補正。 */
    int columnYOffsets[5];

    /** 共通5列の表示有無。 */
    bool columnVisible[5];

    /** セル固有の説明。空文字の場合は表示設定に従う。 */
    string tooltips[5];

    /** セル内の左右余白。 */
    int paddingX;

    /** セル内の上余白。 */
    int paddingY;

    /** 背景・区切りの高さ。 */
    int rowHeight;

    /** 行背景を表示する場合true。 */
    bool showBackground;

    /** 列間の縦区切りを表示する場合true。 */
    bool showSeparators;

    /** 列幅を超える文字を省略する場合true。 */
    bool clipText;

    /** Elliot列を10項目に分割して表示する場合true。 */
    bool splitElliot;

    /** 現在パネルのF/FEの隣に親F/FEを表示する場合true。 */
    bool showParentWave;

    /** 現在・保存パネルの値幅と価格の間にJPY換算を表示する場合true。 */
    bool showJpyPips;

    /** 取得済みレートで換算済みの表示値。 */
    string jpyPipsText;

    /** 保存時の換算率・取得元・時刻の説明。 */
    string jpyPipsTooltip;

    /** GMMAのTrend・Cross列を表示する場合true。 */
    bool showGmma;

    /** GMMA2列の相対横位置。 */
    int gmmaColumnXs[2];

    /** GMMA2列の幅。 */
    int gmmaColumnWidths[2];

    /** Elliot右隣の親波グループを表示する場合true。 */
    bool showParentGroup;

    /** 親波3列の相対横位置。 */
    int parentColumnXs[3];

    /** 親波3列の幅。 */
    int parentColumnWidths[3];

    /** 親区間の日時・価格・取得状態の説明。 */
    string parentTooltip;

    /** 見出し上段のグループ名領域の高さ。0は従来の一段見出し。 */
    int groupHeaderHeight;

    /** 行または見出しの背景色。 */
    color backgroundColor;

    /** 縦区切りの色。 */
    color separatorColor;

    /** 見出し文字の色。 */
    color headerColor;

    /** 背景・区切りのクリック優先度。 */
    long backgroundZOrder;

    /** セル文字のクリック優先度。 */
    long textZOrder;

    /** パネルが所有名を管理する場合の描画先。未指定時は従来の表として描画する。 */
    DrawChartObjectRegistry *objects;

    /**
     * 背景なし・省略なしの5列表示で初期化する。
     */
    ElliotTableLayout() {
        this.originX = 0;
        this.originY = 0;
        this.fontFace = "MS Gothic";
        this.timeFrameHeader = "";
        this.paddingX = 0;
        this.paddingY = 0;
        this.rowHeight = 26;
        this.showBackground = false;
        this.showSeparators = false;
        this.clipText = false;
        this.splitElliot = false;
        this.showJpyPips = false;
        this.showParentWave = false;
        this.jpyPipsText = "—";
        this.jpyPipsTooltip = "JPY換算：未記録";
        this.showGmma = false;
        this.showParentGroup = false;
        this.parentTooltip = "";
        this.groupHeaderHeight = 0;
        this.backgroundColor = C'25,31,41';
        this.separatorColor = C'51,61,77';
        this.headerColor = clrWhite;
        this.backgroundZOrder = 20;
        this.textZOrder = 0;
        this.objects = NULL;
        for (int i = 0; i < 5; i++) {
            this.columnXs[i] = 0;
            this.columnWidths[i] = 0;
            this.columnFontSizes[i] = 11;
            this.columnYOffsets[i] = 0;
            this.columnVisible[i] = true;
            this.tooltips[i] = "";
        }

        for (int i = 0; i < 2; i++) {
            this.gmmaColumnXs[i] = 0;
            this.gmmaColumnWidths[i] = 0;
        }

        for (int i = 0; i < 3; i++) {
            this.parentColumnXs[i] = 0;
            this.parentColumnWidths[i] = 0;
        }
    }
};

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
        static DrawTextFitCache cache;

        return cache.fitText(fromText, fromWidth, fromFontFace, fromSize);
    }

private:
    /**
     * 所有レジストリがある場合は送信済みの整数設定を再利用する。
     */
    static bool setInteger(DrawChartObjectRegistry *fromObjects, const long fromChartId,
            const string fromName, const ENUM_OBJECT_PROPERTY_INTEGER fromProperty, const long fromValue) {
        if (fromObjects != NULL) {
            return fromObjects.setInteger(fromName, fromProperty, fromValue);
        }

        return ObjectSetInteger(fromChartId, fromName, fromProperty, fromValue);
    }

    /**
     * 所有レジストリがある場合は送信済みの文字列設定を再利用する。
     */
    static bool setString(DrawChartObjectRegistry *fromObjects, const long fromChartId,
            const string fromName, const ENUM_OBJECT_PROPERTY_STRING fromProperty, const string fromValue) {
        if (fromObjects != NULL) {
            return fromObjects.setString(fromName, fromProperty, fromValue);
        }

        return ObjectSetString(fromChartId, fromName, fromProperty, fromValue);
    }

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
            success = drawRectangle(fromChartId, fromPrefix + "Background", fromLayout.originX,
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
            if (fromLayout.clipText) {
                text = fitText(text, textWidth,
                    fromLayout.fontFace, fromLayout.columnFontSizes[i]);
            }

            int textX = fromLayout.originX + fromLayout.columnXs[i] + fromLayout.paddingX;
            ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
            if (fromHeader) {
                textX = fromLayout.originX + fromLayout.columnXs[i] + fromLayout.columnWidths[i] / 2;
                anchor = ANCHOR_UPPER;
            }

            bool drawn = drawLabel(fromChartId, fromPrefix + ElliotTableFormatter::columnKey(i),
                text, textX,
                fromLayout.originY + fromLayout.columnYOffsets[i] + fromLayout.paddingY + groupHeight / 2,
                fromLayout.fontFace, fromLayout.columnFontSizes[i], textColor, tooltip,
                fromLayout.textZOrder, fromLayout.objects, anchor);
            success = drawn && success;
            if (showSeparators && i != lastColumn) {
                drawn = drawRectangle(fromChartId, fromPrefix + "Line" + IntegerToString(i),
                    fromLayout.originX + fromLayout.columnXs[i] + fromLayout.columnWidths[i] - 1,
                    fromLayout.originY, 1, height, fromLayout.separatorColor,
                    fromLayout.backgroundZOrder, fromLayout.objects);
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

            if (fromLayout.clipText) {
                text = fitText(text, width - 2 * fromLayout.paddingX, fromLayout.fontFace, fontSize);
            }

            int textX = positionX + fromLayout.paddingX;
            ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
            if (fromHeader) {
                textX = positionX + width / 2;
                anchor = ANCHOR_UPPER;
            }

            bool drawn = drawLabel(fromChartId, fromPrefix + "Parent" + keys[i], text, textX,
                fromLayout.originY + groupHeight + fromLayout.paddingY, fromLayout.fontFace,
                fontSize, textColor, tooltip, fromLayout.textZOrder, fromLayout.objects, anchor);
            success = drawn && success;
            if (fromLayout.showSeparators || groupHeight > 0) {
                int lineTop = fromLayout.originY + groupHeight;
                int lineHeight = fromLayout.rowHeight;
                if (i == 0) {
                    lineTop = fromLayout.originY;
                    lineHeight += groupHeight;
                }

                drawn = drawRectangle(fromChartId, fromPrefix + "ParentLine" + IntegerToString(i),
                    positionX - 1, lineTop, 1, lineHeight, fromLayout.separatorColor,
                    fromLayout.backgroundZOrder, fromLayout.objects);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            int width = fromLayout.parentColumnXs[2] + fromLayout.parentColumnWidths[2]
                - fromLayout.parentColumnXs[0];
            bool drawn = drawGroupHeader(fromChartId, fromPrefix + "GroupParent", "親波",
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

            if (fromLayout.clipText) {
                text = fitText(text, fromLayout.gmmaColumnWidths[i] - 2 * fromLayout.paddingX,
                    fromLayout.fontFace, fromLayout.columnFontSizes[4]);
            }

            int positionX = fromLayout.originX + fromLayout.gmmaColumnXs[i];
            int textX = positionX + fromLayout.paddingX;
            ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
            if (fromHeader) {
                textX = positionX + fromLayout.gmmaColumnWidths[i] / 2;
                anchor = ANCHOR_UPPER;
            }

            bool drawn = drawLabel(fromChartId, fromPrefix + "Gmma" + names[i], text,
                textX, fromLayout.originY + groupHeight + fromLayout.paddingY,
                fromLayout.fontFace, fromLayout.columnFontSizes[4], textColor, tooltip,
                fromLayout.textZOrder, fromLayout.objects, anchor);
            success = drawn && success;
            if (showSeparators) {
                int lineTop = fromLayout.originY;
                int lineHeight = fromLayout.rowHeight + groupHeight;
                if (i == 0) {
                    lineTop += groupHeight;
                    lineHeight = fromLayout.rowHeight;
                }

                drawn = drawRectangle(fromChartId, fromPrefix + "GmmaLine" + IntegerToString(i),
                    positionX + fromLayout.gmmaColumnWidths[i] - 1, lineTop, 1, lineHeight,
                    fromLayout.separatorColor, fromLayout.backgroundZOrder, fromLayout.objects);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            int left = MathMin(fromLayout.gmmaColumnXs[0], fromLayout.gmmaColumnXs[1]);
            int right = MathMax(fromLayout.gmmaColumnXs[0] + fromLayout.gmmaColumnWidths[0],
                fromLayout.gmmaColumnXs[1] + fromLayout.gmmaColumnWidths[1]);
            bool drawn = drawGroupHeader(fromChartId, fromPrefix + "GroupGmma", "GMMA",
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
            fromLayout.showParentWave, fromLayout.showJpyPips, columns, widths);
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

            if (fromLayout.clipText) {
                text = fitText(text, right - left - 2 * fromLayout.paddingX,
                    fromLayout.fontFace, fromLayout.columnFontSizes[4]);
            }

            int textX = positionX + fromLayout.paddingX;
            ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
            if (fromHeader) {
                textX = positionX + (right - left) / 2;
                anchor = ANCHOR_UPPER;
            }

            bool drawn = drawLabel(fromChartId, key, text, textX,
                fromLayout.originY + groupHeight + fromLayout.columnYOffsets[4] + fromLayout.paddingY,
                fromLayout.fontFace, fromLayout.columnFontSizes[4], textColor, tooltip,
                fromLayout.textZOrder, fromLayout.objects, anchor);
            success = drawn && success;
            if (showSeparators && i < columnCount - 1) {
                drawn = drawRectangle(fromChartId, fromPrefix + "ElliotLine" + IntegerToString(i),
                    positionX + right - left - 1, fromLayout.originY + groupHeight, 1, fromLayout.rowHeight,
                    fromLayout.separatorColor, fromLayout.backgroundZOrder, fromLayout.objects);
                success = drawn && success;
            }
        }

        if (groupHeight > 0) {
            bool drawn = drawGroupHeader(fromChartId, fromPrefix + "GroupElliot", "Elliot",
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
     * グループ名を上段の中央に置き、その下だけを水平線で区切る。
     */
    static bool drawGroupHeader(const long fromChartId, const string fromName, const string fromText,
            const int fromX, const int fromWidth, const ElliotTableLayout &fromLayout) {
        string text = fitText(fromText, fromWidth - 2 * fromLayout.paddingX,
            fromLayout.fontFace, fromLayout.columnFontSizes[4]);
        bool drawn = drawLabel(fromChartId, fromName, text, fromX + fromWidth / 2,
            fromLayout.originY + 1, fromLayout.fontFace, fromLayout.columnFontSizes[4],
            fromLayout.headerColor, fromText, fromLayout.textZOrder, fromLayout.objects, ANCHOR_UPPER);
        bool success = drawn;

        drawn = drawRectangle(fromChartId, fromName + "Line", fromX,
            fromLayout.originY + fromLayout.groupHeaderHeight - 1, fromWidth, 1,
            fromLayout.separatorColor, fromLayout.backgroundZOrder, fromLayout.objects);

        return drawn && success;
    }

    /**
     * 所有するラベルを作成・更新する。
     */
    static bool drawLabel(const long fromChartId, const string fromName, const string fromText,
            const int fromX, const int fromY, const string fromFontFace, const int fromSize,
            const color fromColor, const string fromTooltip, const long fromZOrder,
            DrawChartObjectRegistry *fromObjects = NULL, const ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER) {
        if (StringLen(fromText) == 0) {
            if (fromObjects != NULL) {
                return true;
            }

            if (ObjectFind(fromChartId, fromName) >= 0) {
                return ObjectDelete(fromChartId, fromName);
            }

            return true;
        }

        if (fromObjects != NULL) {
            if (!fromObjects.ensure(fromName, OBJ_LABEL)) {
                return false;
            }
        } else if (ObjectFind(fromChartId, fromName) < 0
                && !ObjectCreate(fromChartId, fromName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        return setInteger(fromObjects, fromChartId, fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_ANCHOR, fromAnchor)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_XDISTANCE, fromX)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_YDISTANCE, fromY)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_COLOR, fromColor)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_FONTSIZE, fromSize)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_BACK, false)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_SELECTABLE, false)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_HIDDEN, true)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_ZORDER, fromZOrder)
            && setString(fromObjects, fromChartId, fromName, OBJPROP_FONT, fromFontFace)
            && setString(fromObjects, fromChartId, fromName, OBJPROP_TEXT, fromText)
            && setString(fromObjects, fromChartId, fromName, OBJPROP_TOOLTIP, fromTooltip);
    }

    /**
     * セルの背景または縦区切りを作成・更新する。
     */
    static bool drawRectangle(const long fromChartId, const string fromName, const int fromX,
            const int fromY, const int fromWidth, const int fromHeight, const color fromColor,
            const long fromZOrder, DrawChartObjectRegistry *fromObjects = NULL, const bool fromManagedCheck = false) {
        if (fromObjects != NULL) {
            if (!fromObjects.ensure(fromName, OBJ_RECTANGLE_LABEL, fromManagedCheck)) {
                return false;
            }
        } else if (ObjectFind(fromChartId, fromName) < 0
                && !ObjectCreate(fromChartId, fromName, OBJ_RECTANGLE_LABEL, 0, 0, 0)) {
            return false;
        }

        return setInteger(fromObjects, fromChartId, fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_XDISTANCE, fromX)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_YDISTANCE, fromY)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_XSIZE, fromWidth)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_YSIZE, fromHeight)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_BGCOLOR, fromColor)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_BORDER_TYPE, BORDER_FLAT)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_COLOR, clrSlateGray)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_BACK, false)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_SELECTABLE, false)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_HIDDEN, true)
            && setInteger(fromObjects, fromChartId, fromName, OBJPROP_ZORDER, fromZOrder)
            && setString(fromObjects, fromChartId, fromName, OBJPROP_TOOLTIP, "\n");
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
