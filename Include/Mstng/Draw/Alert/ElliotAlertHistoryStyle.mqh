//+------------------------------------------------------------------+
//|                                      ElliotAlertHistoryStyle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ALERT_HISTORY_STYLE_MQH
#define MSTNG_ELLIOT_ALERT_HISTORY_STYLE_MQH

/**
 * アラート履歴の操作欄と一覧で使うボタン・ラベルの表示属性を設定する。
 * オブジェクトの生成、名前付け、押下状態の管理は各画面が行う。
 */
class ElliotAlertHistoryStyle {
public:
    /**
     * ボタンの寸法と枠を設定する。
     */
    static void setButtonFrame(const long fromChartId, const string fromName,
            const int fromWidth, const int fromHeight, const color fromBackground, const color fromBorder) {
        ObjectSetInteger(fromChartId, fromName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_BGCOLOR, fromBackground);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_BORDER_COLOR, fromBorder);
    }

    /**
     * 文字の表示位置・書式とクリック優先度を設定する。優先度未指定のラベルは既存値を維持する。
     */
    static void setText(const long fromChartId, const string fromName, const int fromX, const int fromY,
            const color fromColor, const string fromText, const string fromTooltip, const long fromZOrder = -1) {
        ObjectSetInteger(fromChartId, fromName, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_COLOR, fromColor);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(fromChartId, fromName, OBJPROP_HIDDEN, true);
        if (fromZOrder >= 0) {
            ObjectSetInteger(fromChartId, fromName, OBJPROP_ZORDER, fromZOrder);
        }

        ObjectSetString(fromChartId, fromName, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(fromChartId, fromName, OBJPROP_TEXT, fromText);
        ObjectSetString(fromChartId, fromName, OBJPROP_TOOLTIP, fromTooltip);
    }
};

#endif // MSTNG_ELLIOT_ALERT_HISTORY_STYLE_MQH
