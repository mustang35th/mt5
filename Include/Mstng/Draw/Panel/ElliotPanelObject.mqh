//+------------------------------------------------------------------+
//|                                            ElliotPanelObject.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_OBJECT_MQH
#define MSTNG_ELLIOT_PANEL_OBJECT_MQH

/**
 * 一覧と観測状態欄で使う固定位置の描画部品を生成する。
 * 表示位置の計算・オブジェクトの所有と削除は各画面が担当する。
 */
class ElliotPanelObject {
public:
    /**
     * 一覧と観測のタイトル背景と見出しを同じ順序で作成する。
     * 距離は呼出元で基準角に合わせて変換し、失敗時はパネル単位で回収する。
     */
    static bool createTitle(const long fromChartId, const string fromPrefix, const ENUM_BASE_CORNER fromCorner,
            const int fromBackgroundX, const int fromBackgroundY, const int fromPanelWidth, const int fromHeaderHeight,
            const color fromBackground, const int fromTextX, const int fromTextY, const int fromFontSize,
            const color fromColor, const string fromFontName, const string fromText, const bool fromObservation) {
        if (!createRectangle(fromChartId, fromPrefix + "TitleBackground", fromCorner, fromBackgroundX,
                fromBackgroundY, fromPanelWidth - 2, fromHeaderHeight, fromBackground, fromBackground, 1, fromObservation)) {
            return false;
        }

        return createLabel(fromChartId, fromPrefix + "Title", fromCorner, ANCHOR_LEFT_UPPER,
            fromTextX, fromTextY, fromFontSize, fromColor, fromFontName, fromText, fromObservation);
    }

    /**
     * パネル背景を作成し、指定されたクリック優先度を設定する。
     */
    static bool createRectangle(
        const long fromChartId, const string fromObjectName, const ENUM_BASE_CORNER fromCorner,
        const int fromXDistance, const int fromYDistance, const int fromWidth, const int fromHeight,
        const color fromBackgroundColor, const color fromBorderColor, const int fromZOrder,
        const bool fromSetSolidBorder
    ) {
        if (!ObjectCreate(fromChartId, fromObjectName, OBJ_RECTANGLE_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_CORNER, fromCorner);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_XDISTANCE, fromXDistance);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_YDISTANCE, fromYDistance);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_BGCOLOR, fromBackgroundColor);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_COLOR, fromBorderColor);
        if (fromSetSolidBorder) {
            ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_STYLE, STYLE_SOLID);
            ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_WIDTH, 1);
        }

        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_BACK, false);
        ElliotPanelObject::setInteraction(fromChartId, fromObjectName, fromZOrder);

        return true;
    }

    /**
     * 文字列を指定位置に配置する。前面指定は観測状態欄でのみ行う。
     */
    static bool createLabel(
        const long fromChartId, const string fromObjectName, const ENUM_BASE_CORNER fromCorner,
        const ENUM_ANCHOR_POINT fromAnchor, const int fromXDistance, const int fromYDistance,
        const int fromFontSize, const color fromColor, const string fromFontName, const string fromText,
        const bool fromSetForeground
    ) {
        if (!ObjectCreate(fromChartId, fromObjectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_CORNER, fromCorner);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_ANCHOR, fromAnchor);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_XDISTANCE, fromXDistance);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_YDISTANCE, fromYDistance);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(fromChartId, fromObjectName, OBJPROP_FONT, fromFontName);
        ObjectSetString(fromChartId, fromObjectName, OBJPROP_TEXT, fromText);
        if (fromSetForeground) {
            ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_BACK, false);
        }

        ElliotPanelObject::setInteraction(fromChartId, fromObjectName, 2);

        return true;
    }

private:
    /**
     * 選択と一覧表示を無効にし、クリック優先度を設定する。
     */
    static void setInteraction(const long fromChartId, const string fromObjectName, const int fromZOrder) {
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_ZORDER, fromZOrder);
    }
};

#endif // MSTNG_ELLIOT_PANEL_OBJECT_MQH
