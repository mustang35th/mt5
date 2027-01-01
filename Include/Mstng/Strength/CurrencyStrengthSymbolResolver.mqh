//+------------------------------------------------------------------+
//|                               CurrencyStrengthSymbolResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_SYMBOL_RESOLVER_MQH
#define MSTNG_CURRENCY_STRENGTH_SYMBOL_RESOLVER_MQH

/**
 * 通貨ペアの正規名から基軸通貨・決済通貨が一致する実シンボルを探す。
 * 完全一致とチャートの接頭辞・接尾辞の優先順は呼び出し側で決める。
 */
class CurrencyStrengthSymbolResolver {
public:
    /**
     * 指定された候補を選択し、元の選択状態を返す。不一致なら元の状態に戻す。
     */
    static bool selectMatchingSymbol(const string fromSymbolName, const string fromCanonicalSymbol,
            bool &wasSelected) {
        bool isCustom = false;
        if (!SymbolExist(fromSymbolName, isCustom)) {
            return false;
        }

        wasSelected = (bool)SymbolInfoInteger(fromSymbolName, SYMBOL_SELECT);
        if (!SymbolSelect(fromSymbolName, true)) {
            return false;
        }

        if (SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_BASE) == StringSubstr(fromCanonicalSymbol, 0, 3)
                && SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_PROFIT) == StringSubstr(fromCanonicalSymbol, 3, 3)) {
            return true;
        }

        if (!wasSelected) {
            SymbolSelect(fromSymbolName, false);
        }

        return false;
    }

    /**
     * 正規名を含む最短の一致候補を選択する。同じ長さでは先に見つけた候補を優先する。
     */
    static string findShortest(const string fromCanonicalSymbol) {
        string resolvedSymbol = "";
        bool resolvedWasSelected = false;
        int total = SymbolsTotal(false);
        for (int i = 0; i < total; i++) {
            string candidate = SymbolName(i, false);
            if (candidate == "" || StringFind(candidate, fromCanonicalSymbol) < 0
                    || (resolvedSymbol != "" && StringLen(candidate) >= StringLen(resolvedSymbol))) {
                continue;
            }

            bool wasSelected = false;
            if (!selectMatchingSymbol(candidate, fromCanonicalSymbol, wasSelected)) {
                continue;
            }

            if (resolvedSymbol != "" && !resolvedWasSelected) {
                SymbolSelect(resolvedSymbol, false);
            }

            resolvedSymbol = candidate;
            resolvedWasSelected = wasSelected;
        }

        return resolvedSymbol;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_SYMBOL_RESOLVER_MQH
