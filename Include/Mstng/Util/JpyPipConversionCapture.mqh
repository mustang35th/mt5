//+------------------------------------------------------------------+
//|                                      JpyPipConversionCapture.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_JPY_PIP_CONVERSION_CAPTURE_MQH
#define MSTNG_JPY_PIP_CONVERSION_CAPTURE_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * 保存する瞬間の気配を取得する。過去足や表示時のレートで補完しない。
 */
class JpyPipConversionCapture {
public:
    /**
     * 接尾辞付き銘柄も通貨属性で解決する。取得失敗はUNAVAILABLEで保存可能。
     */
    static void capture(const string fromSymbol, JpyPipConversion &fromResult) {
        fromResult.clear();
        fromResult.status = "UNAVAILABLE";
        fromResult.capturedTime = TimeCurrent();
        fromResult.pipSize = RateUtil::pipsToPrice(1.0, fromSymbol);
        if (!MathIsValidNumber(fromResult.pipSize) || fromResult.pipSize <= 0 || fromResult.pipSize == EMPTY_VALUE) {
            fromResult.pipSize = 0;

            return;
        }

        string quote = SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_PROFIT);
        if (quote == "" || fromResult.capturedTime <= 0) {
            return;
        }

        if (quote == "JPY") {
            fromResult.rate = 1;
            fromResult.symbolName = "JPY";
            fromResult.status = "IDENTITY";

            return;
        }

        if (trySymbol(quote + "JPY", quote, false, fromResult)
                || trySymbol("JPY" + quote, quote, true, fromResult)) {
            return;
        }

        tryBrokerSymbol(quote, fromResult);
    }

private:
    /**
     * 標準名で取得できない場合の銘柄検索結果だけを、決済通貨ごとに最大16件保持する。
     * 気配は毎回取得し、失敗・口座変更・銘柄数変更・60秒経過時は再検索する。
     * 見つからなかった結果は保持せず、次回も取得を試みる。
     */
    static bool tryBrokerSymbol(const string fromQuote, JpyPipConversion &fromResult) {
        static string cachedQuotes[16];
        static string cachedSymbols[16];
        static ulong resolvedTicks[16];
        static string cachedServer = "";
        static long cachedLogin = 0;
        static int cachedCount = -1;
        static int nextSlot = 0;

        string server = AccountInfoString(ACCOUNT_SERVER);
        long login = AccountInfoInteger(ACCOUNT_LOGIN);
        int count = SymbolsTotal(false);
        if (server != cachedServer || login != cachedLogin || count != cachedCount) {
            for (int i = 0; i < ArraySize(cachedQuotes); i++) {
                cachedQuotes[i] = "";
                cachedSymbols[i] = "";
                resolvedTicks[i] = 0;
            }

            cachedServer = server;
            cachedLogin = login;
            cachedCount = count;
            nextSlot = 0;
        }

        ulong nowTick = GetTickCount64();
        int slot = -1;
        for (int i = 0; i < ArraySize(cachedQuotes); i++) {
            if (cachedQuotes[i] == fromQuote) {
                slot = i;
                break;
            }
        }

        if (slot >= 0) {
            if (nowTick >= resolvedTicks[slot] && nowTick - resolvedTicks[slot] < 60000
                    && (trySymbol(cachedSymbols[slot], fromQuote, false, fromResult)
                        || trySymbol(cachedSymbols[slot], fromQuote, true, fromResult))) {
                return true;
            }

            cachedQuotes[slot] = "";
            cachedSymbols[slot] = "";
        }

        for (int i = 0; i < count; i++) {
            string symbol = SymbolName(i, false);
            if (trySymbol(symbol, fromQuote, false, fromResult)
                    || trySymbol(symbol, fromQuote, true, fromResult)) {
                if (slot < 0) {
                    slot = nextSlot;
                    nextSlot = (nextSlot + 1) % ArraySize(cachedQuotes);
                }

                cachedQuotes[slot] = fromQuote;
                cachedSymbols[slot] = symbol;
                resolvedTicks[slot] = nowTick;

                return true;
            }
        }

        return false;
    }

    /**
     * 直接ペアはBid、逆ペアはAskの逆数を使用し、未来の気配を拒否する。
     */
    static bool trySymbol(const string fromSymbol, const string fromQuote, const bool fromInverse,
            JpyPipConversion &fromResult) {
        string base = fromQuote;
        string quote = "JPY";
        if (fromInverse) {
            base = "JPY";
            quote = fromQuote;
        }

        if (SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_BASE) != base
                || SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_PROFIT) != quote
                || !SymbolSelect(fromSymbol, true)) {
            return false;
        }

        MqlTick tick;
        if (!SymbolInfoTick(fromSymbol, tick) || tick.time <= 0 || tick.time > fromResult.capturedTime) {
            return false;
        }

        double price = tick.bid;
        if (fromInverse) {
            price = tick.ask;
        }

        if (!MathIsValidNumber(price) || price <= 0 || price == EMPTY_VALUE) {
            return false;
        }

        fromResult.rate = price;
        fromResult.status = "DIRECT_BID";
        if (fromInverse) {
            fromResult.rate = 1.0 / price;
            fromResult.status = "INVERSE_ASK";
        }

        fromResult.symbolName = fromSymbol;
        fromResult.rateTime = tick.time;

        return true;
    }
};

#endif
