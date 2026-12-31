//+------------------------------------------------------------------+
//|                                      ElliotTableCellRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TABLE_CELL_RENDERER_MQH
#define MSTNG_ELLIOT_TABLE_CELL_RENDERER_MQH

#include <Mstng\Draw\Cache\DrawTextFitCache.mqh>
#include <Mstng\Draw\Panel\ElliotPanelAuditPolicy.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableLayout.mqh>

/**
 * 基本列とグループ列の文字配置・幅調整・区切り線を同じ手順で描画する。
 * セルの表示値と強調色は呼出元が決める。
 */
class ElliotTableCellRenderer {
public:
    /**
     * 見出しは中央、値は左揃えとし、列ごとの文字幅と縦位置を維持する。
     */
    static bool drawCell(const long fromChartId, const string fromName, const ElliotTableLayout &fromLayout,
            const bool fromHeader, const string fromText, const color fromColor, const string fromTooltip,
            const int fromX, const int fromWidth, const int fromOffsetY, const int fromSize, const int fromTextWidth) {
        string text = fromText;
        if (fromLayout.clipText) {
            text = fitText(text, fromTextWidth, fromLayout.fontFace, fromSize);
        }

        int textX = fromX + fromLayout.paddingX;
        ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
        if (fromHeader) {
            textX = fromX + fromWidth / 2;
            anchor = ANCHOR_UPPER;
        }

        return drawLabel(fromChartId, fromName, text, textX, fromLayout.originY + fromOffsetY + fromLayout.paddingY,
            fromLayout.fontFace, fromSize, fromColor, fromTooltip, fromLayout.textZOrder, fromLayout.objects, anchor);
    }

    /**
     * コンパクト波動の末尾に「未」と補完印の幅を確保し、「未」だけを黄色で描く。
     * すべてのラベルで同じ行のクリック判定とツールチップを使用する。
     */
    static bool drawPendingWave(const long fromChartId, const string fromName, const ElliotTableLayout &fromLayout,
            const string fromText, const bool fromAdded, const color fromColor, const string fromTooltip,
            const int fromX, const int fromWidth) {
        string added = "";
        if (fromAdded) {
            added = "★";
        }

        int size = fromLayout.columnFontSizes[4];
        int available = fromWidth - 2 * fromLayout.paddingX;
        int positionX = fromX + fromLayout.paddingX;
        int positionY = fromLayout.originY + fromLayout.columnYOffsets[4] + fromLayout.paddingY;
        string face = fromLayout.fontFace;
        string wave = StringSubstr(fromText, 0, StringLen(fromText) - 1 - StringLen(added));

        uint pendingWidth = 0;
        uint addedWidth = 0;
        uint height = 0;
        bool measured = TextSetFont(face, -10 * size)
            && TextGetSize("未", pendingWidth, height) && pendingWidth > 0
            && (!fromAdded || (TextGetSize(added, addedWidth, height) && addedWidth > 0));
        if (!measured) {
            return drawCell(fromChartId, fromName, fromLayout, false, fromText, fromColor, fromTooltip,
                fromX, fromWidth, fromLayout.columnYOffsets[4], size, available);
        }

        int waveLimit = available - (int)pendingWidth - (int)addedWidth;
        wave = fitText(wave, waveLimit, face, size);
        uint waveWidth = 0;
        if (!TextGetSize(wave, waveWidth, height)) {
            return drawCell(fromChartId, fromName, fromLayout, false, fromText, fromColor, fromTooltip,
                fromX, fromWidth, fromLayout.columnYOffsets[4], size, available);
        }

        bool success = drawLabel(fromChartId, fromName, wave, positionX, positionY,
            face, size, fromColor, fromTooltip, fromLayout.textZOrder, fromLayout.objects);
        positionX += (int)waveWidth;
        success = drawLabel(fromChartId, fromName + "Pending", "未", positionX, positionY,
            face, size, clrYellow, fromTooltip, fromLayout.textZOrder, fromLayout.objects) && success;
        positionX += (int)pendingWidth;

        return drawLabel(fromChartId, fromName + "Added", added, positionX, positionY,
            face, size, fromColor, fromTooltip, fromLayout.textZOrder, fromLayout.objects) && success;
    }

    /**
     * グループ内の線は下段のみ、外側は見出しの上端から描画する。
     */
    static bool drawSeparator(const long fromChartId, const string fromName, const ElliotTableLayout &fromLayout,
            const int fromBoundary, const int fromGroupHeight, const bool fromOuter) {
        int top = fromLayout.originY;
        int height = fromLayout.rowHeight;
        if (fromOuter) {
            height += fromGroupHeight;
        } else {
            top += fromGroupHeight;
        }

        return drawRectangle(fromChartId, fromName, fromBoundary - 1, top, 1, height,
            fromLayout.separatorColor, fromLayout.backgroundZOrder, fromLayout.objects);
    }

    /**
     * 実際のフォント幅で省略し、同じ条件の計測・省略結果を再利用する。
     */
    static string fitText(const string fromText, const int fromWidth,
            const string fromFontFace, const int fromSize) {
        static DrawTextFitCache cache;

        return cache.fitText(fromText, fromWidth, fromFontFace, fromSize, true);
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

private:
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
            if (!fromObjects.ensure(fromName, OBJ_LABEL, false, ElliotPanelAuditPolicy::labelDelayMs(""))) {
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
};

#endif // MSTNG_ELLIOT_TABLE_CELL_RENDERER_MQH
