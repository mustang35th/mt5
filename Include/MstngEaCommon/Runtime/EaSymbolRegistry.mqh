//+------------------------------------------------------------------+
//|                                             EaSymbolRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_SYMBOL_REGISTRY_MQH
#define MSTNG_EA_SYMBOL_REGISTRY_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Util\CurrencyPairResolver.mqh>

/** 全通貨EAの固定銘柄数。 */
#define MSTNG_EA_SYMBOL_COUNT 28

/**
 * 全通貨EAの固定リストを検証し、子Controllerの作成前に銘柄を選択する。
 */
class EaSymbolRegistry {
public:
    /**
     * 起動ごとに空の一覧から検証を開始する。
     */
    EaSymbolRegistry() {
        this.count = 0;
    }

    /**
     * 検証に成功した全銘柄の名前だけを起動中の引継ぎ・親Controller間で共有する。
     * 部分的に選択できた場合は結果を公開しない。
     */
    string ensure(const int fromCount) {
        if (fromCount != ArraySize(this.names)) {
            return "SYMBOL_COUNT_MISMATCH";
        }

        if (this.count == fromCount) {
            return "";
        }

        SymbolNameInfoAll symbols;
        string error = prepare(symbols, fromCount);
        if (error != "") {
            return error;
        }

        for (int i = 0; i < fromCount; i++) {
            this.names[i] = symbols.getSymbolNameInfo(i).symbolName;
        }

        this.count = fromCount;

        return "";
    }

    /**
     * 検証が完了した銘柄数を返す。
     */
    int size() const { return this.count; }

    /**
     * 検証済みの銘柄名を登録順に返す。
     */
    string nameAt(const int fromIndex) const {
        if (fromIndex < 0 || fromIndex >= this.count) {
            return "";
        }

        return this.names[fromIndex];
    }

    /**
     * 共通リストの順序を維持する。登録に失敗した場合は最初の原因を返す。
     * @return 成功時は空文字列。
     */
    static string prepare(SymbolNameInfoAll &fromSymbols, const int fromCount) {
        fromSymbols.setAll();
        if (fromSymbols.size() != fromCount) {
            return "SYMBOL_COUNT_MISMATCH";
        }

        for (int i = 0; i < fromSymbols.size(); i++) {
            SymbolNameInfo *symbol = fromSymbols.getSymbolNameInfo(i);
            if (symbol == NULL || symbol.symbolName == "" || !symbol.isTarget) {
                return "INVALID_SYMBOL_LIST";
            }

            for (int j = 0; j < i; j++) {
                SymbolNameInfo *previousSymbol = fromSymbols.getSymbolNameInfo(j);
                if (previousSymbol.symbolName == symbol.symbolName) {
                    return "DUPLICATE_SYMBOL: " + symbol.symbolName;
                }
            }

            if (CurrencyPairResolver::resolve(symbol.symbolName, CURRENCY_PAIR_EXACT_ONLY) == "") {
                return "SYMBOL_UNAVAILABLE: " + symbol.symbolName;
            }
        }

        return "";
    }

private:
    /** 検証済みの銘柄名。 */
    string names[MSTNG_EA_SYMBOL_COUNT];

    /** 検証が完了するまでは0。 */
    int count;
};

#endif // MSTNG_EA_SYMBOL_REGISTRY_MQH
