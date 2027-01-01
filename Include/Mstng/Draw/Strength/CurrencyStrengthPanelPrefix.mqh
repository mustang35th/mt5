//+------------------------------------------------------------------+
//|                                  CurrencyStrengthPanelPrefix.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PANEL_PREFIX_MQH
#define MSTNG_CURRENCY_STRENGTH_PANEL_PREFIX_MQH

/**
 * パネルごとの採番位置から、使用されていないオブジェクト接頭辞を取得する。
 */
class CurrencyStrengthPanelPrefix {
public:
    /**
     * 本体と、指定された場合は見出しの残存も確認して連番を進める。
     */
    static string allocate(const long fromChartId, const string fromBase, int &fromNextIndex,
            const string fromHeading = "") {
        string prefix;
        do {
            prefix = fromBase + IntegerToString(fromNextIndex) + "_";
            fromNextIndex++;
        } while (ObjectFind(fromChartId, prefix + "Panel") >= 0
                || (fromHeading != "" && ObjectFind(fromChartId, prefix + fromHeading) >= 0));

        return prefix;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PANEL_PREFIX_MQH
