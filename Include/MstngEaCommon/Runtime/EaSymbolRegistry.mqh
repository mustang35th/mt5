//+------------------------------------------------------------------+
//|                                             EaSymbolRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_SYMBOL_REGISTRY_MQH
#define MSTNG_EA_SYMBOL_REGISTRY_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>

/**
 * 全通貨EAの固定リストを検証し、子Controllerの作成前に銘柄を選択する。
 */
class EaSymbolRegistry {
public:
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

            if (!SymbolSelect(symbol.symbolName, true)) {
                return "SYMBOL_UNAVAILABLE: " + symbol.symbolName;
            }
        }

        return "";
    }
};

#endif // MSTNG_EA_SYMBOL_REGISTRY_MQH
