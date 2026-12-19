//+------------------------------------------------------------------+
//|                                   ElliotTargetSymbolResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_TARGET_SYMBOL_RESOLVER_MQH
#define MSTNG_ZZE_ELLIOT_TARGET_SYMBOL_RESOLVER_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 全通貨の観測と一覧で共通の銘柄選択。正規名を優先し、同じ長さなら先に見つかった候補を使う。
 */
class ElliotTargetSymbolResolver {
public:
    /**
     * 28通貨の正規名をブローカーの実シンボル名へ解決する。
     *
     * 完全一致を優先し、接頭辞または接尾辞付き候補では通貨属性が一致する
     * 最短名を選択する。解決結果はSymbolNameInfoへ反映する。
     *
     * @param fromSymbols 対象の通貨一覧
     * @param fromLogger 失敗時のログ出力先
     * @return 全28通貨を解決できた場合true
     */
    static bool resolveTargetSymbols(SymbolNameInfoAll *fromSymbols, Logger &fromLogger) {
        if (fromSymbols == NULL
                || fromSymbols.size() != 28) {
            return false;
        }

        for (int i = 0; i < fromSymbols.size(); i++) {
            SymbolNameInfo *info =
                fromSymbols.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                return false;
            }

            string resolvedSymbolName =
                resolveSymbolName(info.symbolName);

            if (resolvedSymbolName == "") {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to resolve symbol=" + info.symbolName
                );

                return false;
            }

            info.symbolName = resolvedSymbolName;
        }

        return true;
    }

private:
    /**
     * 正規通貨ペア名に対応する実シンボル名を取得する。
     *
     * @param fromCanonicalSymbolName 6文字の正規通貨ペア名
     * @return 解決した実シンボル名。存在しない場合は空文字
     */
    static string resolveSymbolName(const string fromCanonicalSymbolName) {
        bool isCustom = false;

        if (SymbolExist(fromCanonicalSymbolName, isCustom)
                && SymbolSelect(fromCanonicalSymbolName, true)) {
            return fromCanonicalSymbolName;
        }

        string expectedBase = StringSubstr(fromCanonicalSymbolName, 0, 3);
        string expectedProfit = StringSubstr(fromCanonicalSymbolName, 3, 3);
        string resolvedSymbolName = "";
        int resolvedLength = 0;
        int total = SymbolsTotal(false);

        for (int i = 0; i < total; i++) {
            string candidate = SymbolName(i, false);

            if (candidate == ""
                    || StringFind(candidate, fromCanonicalSymbolName) < 0
                    || !SymbolSelect(candidate, true)
                    || SymbolInfoString(candidate, SYMBOL_CURRENCY_BASE)
                        != expectedBase
                    || SymbolInfoString(candidate, SYMBOL_CURRENCY_PROFIT)
                        != expectedProfit) {
                continue;
            }

            int candidateLength = StringLen(candidate);

            if (resolvedSymbolName == ""
                    || candidateLength < resolvedLength) {
                resolvedSymbolName = candidate;
                resolvedLength = candidateLength;
            }
        }

        return resolvedSymbolName;
    }
};

#endif // MSTNG_ZZE_ELLIOT_TARGET_SYMBOL_RESOLVER_MQH
