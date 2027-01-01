//+------------------------------------------------------------------+
//|                               CurrencyStrengthRankLabelStyle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LABEL_STYLE_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LABEL_STYLE_MQH

/**
 * 順位履歴の右上ラベルの固定属性を設定する。
 */
class CurrencyStrengthRankLabelStyle {
public:
    /**
     * 行の位置と文字サイズはラベルの種類ごとに指定する。
     */
    static bool configure(const long fromChartId, const string fromObjectName,
            const int fromTop, const int fromFontSize) {
        bool configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_CORNER,
            CORNER_RIGHT_UPPER
        );
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_ANCHOR,
            ANCHOR_RIGHT_UPPER
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_XDISTANCE,
            48
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_YDISTANCE,
            fromTop
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_FONTSIZE,
            fromFontSize
        ) && configured;

        return CurrencyStrengthRankLabelStyle::configureCommon(fromChartId, fromObjectName) && configured;
    }

    /**
     * 固定位置ラベルと最新順位のテキストに共通の属性を設定する。
     */
    static bool configureCommon(const long fromChartId, const string fromObjectName) {
        bool configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_SELECTABLE,
            false
        );
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_SELECTED,
            false
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_HIDDEN,
            true
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_ZORDER,
            2
        ) && configured;
        configured = ObjectSetString(
            fromChartId,
            fromObjectName,
            OBJPROP_FONT,
            "MS Gothic"
        ) && configured;

        return configured;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LABEL_STYLE_MQH
