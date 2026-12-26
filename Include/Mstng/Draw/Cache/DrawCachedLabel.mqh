//+------------------------------------------------------------------+
//|                                              DrawCachedLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CACHED_LABEL_MQH
#define MSTNG_DRAW_CACHED_LABEL_MQH

#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>

/**
 * レジストリを使ったラベルの差分設定を共通化する。
 * 所有先・色・文字・座標は呼出側が決め、成功した設定だけを再利用する。
 */
class DrawCachedLabel {
public:
    /**
     * 指定レジストリで変更した設定だけを送信する。失敗した設定は次回再試行する。
     * @param fromMarker 保存マーカーの送信済み設定をまとめて照合する場合true。
     */
    static bool draw(DrawChartObjectRegistry &fromObjects, const string fromName,
            const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor, const bool fromMarker = false) {
        if (!fromObjects.ensure(fromName, OBJ_LABEL)) {
            return false;
        }

        const string font = "MS Gothic";
        if (fromMarker && fromObjects.matchesMarkerLabel(fromText, fromX, fromY, fromSize, fromColor,
                font, fromTooltip, fromZOrder, fromAnchor)) {
            return true;
        }

        return fromObjects.setInteger(fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && fromObjects.setInteger(fromName, OBJPROP_ANCHOR, fromAnchor)
            && fromObjects.setInteger(fromName, OBJPROP_XDISTANCE, fromX)
            && fromObjects.setInteger(fromName, OBJPROP_YDISTANCE, fromY)
            && fromObjects.setInteger(fromName, OBJPROP_COLOR, fromColor)
            && fromObjects.setInteger(fromName, OBJPROP_FONTSIZE, fromSize)
            && fromObjects.setInteger(fromName, OBJPROP_BACK, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTABLE, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTED, false)
            && fromObjects.setInteger(fromName, OBJPROP_HIDDEN, true)
            && fromObjects.setInteger(fromName, OBJPROP_ZORDER, fromZOrder)
            && fromObjects.setString(fromName, OBJPROP_FONT, font)
            && fromObjects.setString(fromName, OBJPROP_TEXT, fromText)
            && fromObjects.setString(fromName, OBJPROP_TOOLTIP, fromTooltip);
    }
};

#endif // MSTNG_DRAW_CACHED_LABEL_MQH
