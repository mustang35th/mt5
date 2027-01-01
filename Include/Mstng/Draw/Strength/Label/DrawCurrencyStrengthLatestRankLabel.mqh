//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthLatestRankLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_LATEST_RANK_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_LATEST_RANK_LABEL_MQH

/**
 * 全通貨と通貨ペアの最新順位を同じ書式で描画する。
 */
class DrawCurrencyStrengthLatestRankLabel {
public:
    /**
     * 表示先の変更時は再作成し、変更された属性のみを更新する。
     */
    static bool draw(
        const long fromChartId,
        const bool fromCreated,
        const int fromLastSubWindow,
        const string fromObjectName,
        const int fromSubWindow,
        const datetime fromLabelTime,
        const string fromCurrency,
        const int fromRank,
        const color fromColor,
        const bool fromPositionChanged,
        const bool fromTextChanged,
        const bool fromColorChanged,
        const bool fromFixedColor
    ) {
        int objectWindow = ObjectFind(fromChartId, fromObjectName);

        if (objectWindow >= 0 && objectWindow != fromSubWindow) {
            if (!ObjectDelete(fromChartId, fromObjectName)) {
                return false;
            }

            objectWindow = -1;
        }

        bool initializeProperties = objectWindow < 0 || !fromCreated
            || fromLastSubWindow != fromSubWindow;
        double position = (double)(0 - fromRank);

        if (objectWindow < 0
                && !ObjectCreate(
            fromChartId,
            fromObjectName,
            OBJ_TEXT,
            fromSubWindow,
            fromLabelTime,
            position
        )) {
            return false;
        }

        if (initializeProperties && !configureObject(
                fromChartId, fromObjectName, fromFixedColor, fromColor)) {
            return false;
        }

        if ((initializeProperties || fromPositionChanged) && !ObjectMove(
            fromChartId,
            fromObjectName,
            0,
            fromLabelTime,
            position
        )) {
            return false;
        }

        bool configured = true;

        if (!fromFixedColor && (initializeProperties || fromColorChanged)) {
            configured = ObjectSetInteger(
                fromChartId,
                fromObjectName,
                OBJPROP_COLOR,
                fromColor
            );
        }

        if (initializeProperties || fromTextChanged) {
            configured = ObjectSetString(
                fromChartId,
                fromObjectName,
                OBJPROP_TEXT,
                StringFormat("%d:%s", fromRank, fromCurrency)
            ) && configured;
        }

        return configured;
    }

private:
    /**
     * 全通貨の固定色だけは作成時に設定する。
     */
    static bool configureObject(const long fromChartId, const string fromObjectName,
            const bool fromFixedColor, const color fromColor) {
        bool configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_ANCHOR,
            ANCHOR_LEFT
        );
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_FONTSIZE,
            9
        ) && configured;
        if (fromFixedColor) {
            configured = ObjectSetInteger(fromChartId, fromObjectName, OBJPROP_COLOR, fromColor) && configured;
        }

        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_BACK,
            false
        ) && configured;
        configured = ObjectSetInteger(
            fromChartId,
            fromObjectName,
            OBJPROP_SELECTABLE,
            false
        ) && configured;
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

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_LATEST_RANK_LABEL_MQH
