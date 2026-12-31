//+------------------------------------------------------------------+
//|                                         CurrencyPairResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_PAIR_RESOLVER_MQH
#define MSTNG_CURRENCY_PAIR_RESOLVER_MQH

/**
 * 銘柄の用途に応じた選択条件。完全一致を優先する。
 */
enum ENUM_CURRENCY_PAIR_RESOLUTION {
    CURRENCY_PAIR_EXACT_ONLY,       // EAは正規名だけを選択
    CURRENCY_PAIR_FIRST_SHORTEST,   // 観測・Listは同じ長さなら先頭を採用
    CURRENCY_PAIR_UNIQUE_SHORTEST   // 価格履歴・Monitorは候補の一意性を要求
};

/**
 * 正規通貨ペア名から口座の実銘柄を選択する。
 */
class CurrencyPairResolver {
public:
    /**
     * @param fromCanonicalSymbolName 6文字の正規通貨ペア名。
     * @param fromMode 完全一致と候補の選択条件。
     * @return 選択した銘柄名。条件を満たさない場合は空文字。
     */
    static string resolve(const string fromCanonicalSymbolName, const ENUM_CURRENCY_PAIR_RESOLUTION fromMode) {
        if (fromMode == CURRENCY_PAIR_EXACT_ONLY) {
            if (SymbolSelect(fromCanonicalSymbolName, true)) {
                return fromCanonicalSymbolName;
            }

            return "";
        }

        bool strict = fromMode == CURRENCY_PAIR_UNIQUE_SHORTEST;
        string baseCurrency = StringSubstr(fromCanonicalSymbolName, 0, 3);
        string quoteCurrency = StringSubstr(fromCanonicalSymbolName, 3, 3);
        bool custom = false;
        if (SymbolExist(fromCanonicalSymbolName, custom) && (!strict || !custom)
                && SymbolSelect(fromCanonicalSymbolName, true)
                && (!strict || matchesCurrencies(fromCanonicalSymbolName, baseCurrency, quoteCurrency))) {
            return fromCanonicalSymbolName;
        }

        string foundSymbol = "";
        int shortestLength = 0;
        bool ambiguous = false;
        int total = SymbolsTotal(false);
        for (int i = 0; i < total; i++) {
            string candidate = SymbolName(i, false);
            string searchName = candidate;
            if (strict) {
                StringToUpper(searchName);
            }

            if (candidate == "" || StringFind(searchName, fromCanonicalSymbolName) < 0
                    || (strict && (!SymbolExist(candidate, custom) || custom))
                    || !SymbolSelect(candidate, true)
                    || !matchesCurrencies(candidate, baseCurrency, quoteCurrency)) {
                continue;
            }

            int length = StringLen(candidate);
            if (foundSymbol == "" || length < shortestLength) {
                foundSymbol = candidate;
                shortestLength = length;
                ambiguous = false;
            } else if (length == shortestLength && candidate != foundSymbol) {
                ambiguous = true;
            }
        }

        if (strict && (foundSymbol == "" || ambiguous || !SymbolSelect(foundSymbol, true))) {
            return "";
        }

        return foundSymbol;
    }

private:
    /**
     * 基軸通貨と決済通貨が正規通貨ペアの組み合わせと一致するかを確認する。
     */
    static bool matchesCurrencies(const string fromSymbol, const string fromBase, const string fromQuote) {
        return SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_BASE) == fromBase
            && SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_PROFIT) == fromQuote;
    }
};

#endif // MSTNG_CURRENCY_PAIR_RESOLVER_MQH
