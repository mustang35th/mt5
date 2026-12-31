//+------------------------------------------------------------------+
//|                                   PriceHistorySymbolResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_PRICE_HISTORY_SYMBOL_RESOLVER_MQH
#define MSTNG_PRICE_HISTORY_SYMBOL_RESOLVER_MQH

#include <Mstng\Util\CurrencyPairResolver.mqh>

/**
 * 価格履歴を参照する通貨ペアの正規名を、口座の実銘柄名に解決する。
 */
class PriceHistorySymbolResolver {
public:
    /**
     * 正規名を優先し、接頭辞・接尾辞付き銘柄は通貨属性と一意性を確認する。
     *
     * @param fromCanonicalSymbolName 基軸通貨と決済通貨を連ねた6文字の正規名。
     * @return 気配値表示に選択した銘柄名。未解決または候補が曖昧なら空文字。
     */
    static string resolve(const string fromCanonicalSymbolName) {
        return CurrencyPairResolver::resolve(fromCanonicalSymbolName, CURRENCY_PAIR_UNIQUE_SHORTEST);
    }
};

#endif // MSTNG_PRICE_HISTORY_SYMBOL_RESOLVER_MQH
