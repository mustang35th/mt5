//+------------------------------------------------------------------+
//|                                          ElliotPanelElements.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_ELEMENTS_MQH
#define MSTNG_ELLIOT_PANEL_ELEMENTS_MQH

#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Panel\DrawElliotTable.mqh>
#include <Mstng\Draw\Panel\ElliotPanelAuditPolicy.mqh>

/**
 * 波動パネルの各欄で同じ描画世代と成否を共有する。
 * 描画先の生成・切替・解放はDrawElliotPanelが管理する。
 */
class ElliotPanelElements {
public:
    /** 現在描画する世代の接頭辞。 */
    string objectPrefix;

    /** 現在の世代が所有する描画要素。 */
    DrawChartObjectRegistry *objects;

    /** 今回の描画で全オブジェクトを作成できた場合true。 */
    bool drawingSucceeded;

    /**
     * セル幅に収まる文字を描画し、全文をツールチップへ保持する。
     * @param fromAlignment 0は左、1は中央、2は右揃え。
     */
    void drawText(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromWidth, const int fromSize, const color fromColor, const string fromTooltip = "",
            const int fromAlignment = 0) {
        string text = DrawElliotTable::fitText(fromText, fromWidth, "MS Gothic", fromSize);
        if (StringLen(text) == 0) {
            return;
        }

        string name = this.objectPrefix + fromKey;
        int delay = ElliotPanelAuditPolicy::labelDelayMs(fromKey);
        if (!this.objects.ensure(name, OBJ_LABEL, false, delay)) {
            this.drawingSucceeded = false;
            return;
        }

        string tooltip = fromTooltip;
        if (StringLen(tooltip) == 0) {
            tooltip = fromText;
        }
        if (StringLen(tooltip) > 159) {
            tooltip = StringSubstr(tooltip, 0, 158) + "…";
        }

        int anchor = ANCHOR_LEFT_UPPER;
        int left = fromX;
        if (fromAlignment == 1) {
            anchor = ANCHOR_UPPER;
            left += fromWidth / 2;
        } else if (fromAlignment == 2) {
            anchor = ANCHOR_RIGHT_UPPER;
            left += fromWidth;
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_ANCHOR, anchor)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, left)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_COLOR, fromColor)
            && this.objects.setInteger(name, OBJPROP_FONTSIZE, fromSize)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_ZORDER, 32)
            && this.objects.setString(name, OBJPROP_FONT, "MS Gothic")
            && this.objects.setString(name, OBJPROP_TEXT, text)
            && this.objects.setString(name, OBJPROP_TOOLTIP, tooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }

    /**
     * 枠の背景を描画する。
     */
    void drawBackground(const string fromKey, const int fromX, const int fromY, const int fromWidth,
            const int fromHeight, const color fromColor, const long fromZOrder, const string fromTooltip = "\n") {
        string name = this.objectPrefix + fromKey;
        if (!this.objects.ensure(name, OBJ_RECTANGLE_LABEL, true)) {
            this.drawingSucceeded = false;
            return;
        }

        string tooltip = fromTooltip;
        if (StringLen(tooltip) > 159) {
            tooltip = StringSubstr(tooltip, 0, 158) + "…";
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.objects.setInteger(name, OBJPROP_YSIZE, fromHeight)
            && this.objects.setInteger(name, OBJPROP_BGCOLOR, fromColor)
            && this.objects.setInteger(name, OBJPROP_BORDER_TYPE, BORDER_FLAT)
            && this.objects.setInteger(name, OBJPROP_COLOR, clrSlateGray)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_ZORDER, fromZOrder)
            && this.objects.setString(name, OBJPROP_TOOLTIP, tooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }

    /**
     * 共通操作ボタンを描画し、無効な移動先は灰色で表示する。
     */
    void drawButton(const string fromKey, const string fromText, const string fromTooltip,
            const int fromX, const int fromY, const int fromWidth, const bool fromEnabled) {
        string name = this.objectPrefix + fromKey;
        if (!this.objects.ensure(name, OBJ_BUTTON, false, ElliotPanelAuditPolicy::buttonDelayMs())) {
            this.drawingSucceeded = false;
            return;
        }

        if (this.objects.needsButtonReset()) {
            DrawWorkload::recordButtonWrites();
            if (!this.objects.setInteger(name, OBJPROP_STATE, false)) {
                this.drawingSucceeded = false;
                return;
            }
        }

        color textColor = clrWhiteSmoke;
        if (!fromEnabled) {
            textColor = clrGray;
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.objects.setInteger(name, OBJPROP_YSIZE, 22)
            && this.objects.setInteger(name, OBJPROP_BGCOLOR, C'45,53,66')
            && this.objects.setInteger(name, OBJPROP_COLOR, textColor)
            && this.objects.setInteger(name, OBJPROP_FONTSIZE, 9)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_ZORDER, 33)
            && this.objects.setString(name, OBJPROP_FONT, "MS Gothic")
            && this.objects.setString(name, OBJPROP_TEXT, fromText)
            && this.objects.setString(name, OBJPROP_TOOLTIP, fromTooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }
};

#endif // MSTNG_ELLIOT_PANEL_ELEMENTS_MQH
