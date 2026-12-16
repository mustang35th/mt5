//+------------------------------------------------------------------+
//|                                    CurrencyStrengthPanelText.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_CURRENCY_STRENGTH_PANEL_TEXT_MQH
#define MSTNG_INDICATOR_CURRENCY_STRENGTH_PANEL_TEXT_MQH

#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>

/**
 * 現在・補正比較・保存観測の各パネルで共通の通貨強弱表示を組み立てる。
 */
class CurrencyStrengthPanelText {
public:
    /**
     * 投票方式の短い表示名を返す。方式の有効性は取得側で検証する。
     */
    static string getWeightLabel(const CurrencyStrengthVoteWeightMode fromMode) {
        if (fromMode == CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED) {
            return "加重";
        }

        return "均等";
    }
};

#endif // MSTNG_INDICATOR_CURRENCY_STRENGTH_PANEL_TEXT_MQH
