//+------------------------------------------------------------------+
//|                                     CurrencyStrengthPairInfo.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_CURRENCY_STRENGTH_PAIR_INFO_MQH
#define MSTNG_INDICATOR_CURRENCY_STRENGTH_PAIR_INFO_MQH

/**
 * 銘柄の基軸通貨と決済通貨。取得先ごとに必要な通貨コードの条件を選択する。
 */
struct CurrencyStrengthPairInfo {
    /** 基軸通貨。 */
    string baseCurrency;

    /** 決済通貨。 */
    string quoteCurrency;

    /**
     * 銘柄の通貨コードを取得する。
     */
    void load(const string fromSymbolName) {
        this.baseCurrency = SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_BASE);
        this.quoteCurrency = SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_PROFIT);
    }

    /**
     * 順位取得に必要な両通貨が設定されているか確認する。
     */
    bool hasBoth() const {
        return this.baseCurrency != "" && this.quoteCurrency != "";
    }

    /**
     * 履歴を比較できる異なる通貨の組み合わせか確認する。
     */
    bool isDistinctPair() const {
        return this.hasBoth() && this.baseCurrency != this.quoteCurrency;
    }
};

#endif // MSTNG_INDICATOR_CURRENCY_STRENGTH_PAIR_INFO_MQH
