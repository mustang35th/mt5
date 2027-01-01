//+------------------------------------------------------------------+
//|                           DrawCurrencyStrengthComparisonBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_COMPARISON_BASE_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_COMPARISON_BASE_MQH

/**
 * 通貨比較と地域比較で共用する描画部品。
 */
class DrawCurrencyStrengthComparisonBase {
protected:
    /** 描画対象チャートID。 */
    long chartId;

    /** 専用オブジェクト名プレフィックス。 */
    string objectPrefix;

    /** パネル左位置。 */
    int xDistance;

    /** パネル上位置。 */
    int yDistance;

    /** 表示フォント。 */
    string fontName;

    /** 補助文字色。 */
    color mutedColor;

    /** パネル幅。 */
    int panelWidth;

    /** 地域順位比較では既定のツールチップを表示しない。 */
    bool suppressLabelTooltip;

    /**
     * 固定文字ラベルを生成する。
     *
     * @return オブジェクトを生成できた場合true。
     */
    bool createLabel(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromFontSize, const color fromColor, const string fromText) {
        string objectName = this.objectPrefix + fromSuffix;
        if (!ObjectCreate(this.chartId, objectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        this.configureObject(objectName, 2);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XDISTANCE, this.xDistance + fromLeft);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE, this.yDistance + fromTop);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(this.chartId, objectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, fromText);

        if (this.suppressLabelTooltip) {
            ObjectSetString(this.chartId, objectName, OBJPROP_TOOLTIP, "\n");
        }

        return true;
    }

    /**
     * 固定矩形を生成する。
     *
     * @return オブジェクトを生成できた場合true。
     */
    bool createRectangle(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromWidth, const int fromHeight, const color fromBackground,
            const color fromBorder) {
        string objectName = this.objectPrefix + fromSuffix;
        if (!ObjectCreate(this.chartId, objectName, OBJ_RECTANGLE_LABEL, 0, 0, 0)) {
            return false;
        }

        this.configureObject(objectName, 0);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XDISTANCE, this.xDistance + fromLeft);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE, this.yDistance + fromTop);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BGCOLOR, fromBackground);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, fromBorder);

        return true;
    }

    /**
     * チャートの移動や拡縮から独立したオブジェクト属性を設定する。
     *
     * @param fromObjectName 対象名。
     * @param fromZOrder クリックの優先度。
     */
    void configureObject(const string fromObjectName, const int fromZOrder) {
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, fromZOrder);
    }

    /**
     * 各比較画面の説明文で解除ボタンを生成する。
     */
    bool createSelectionButton(const string fromTooltip) {
        string objectName = this.objectPrefix + "ClearSelection";
        if (!ObjectCreate(this.chartId, objectName, OBJ_BUTTON, 0, 0, 0)) {
            return false;
        }

        this.configureObject(objectName, 3);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XDISTANCE,
            this.xDistance + this.panelWidth - 66);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE, this.yDistance + 29);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XSIZE, 52);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YSIZE, 22);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_FONTSIZE, 10);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, this.mutedColor);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BGCOLOR, C'35,35,35');
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BORDER_COLOR, clrDimGray);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_STATE, false);
        ObjectSetString(this.chartId, objectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, "解除");
        ObjectSetString(this.chartId, objectName, OBJPROP_TOOLTIP,
            fromTooltip);

        return true;
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_COMPARISON_BASE_MQH
