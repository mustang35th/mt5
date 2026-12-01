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

        // 標準名で取得できないブローカーは、通貨属性が一致する銘柄を探す。
        int count = SymbolsTotal(false);
        for (int i = 0; i < count; i++) {
            string symbol = SymbolName(i, false);
            if (trySymbol(symbol, quote, false, fromResult)
                    || trySymbol(symbol, quote, true, fromResult)) {
                return;
            }
        }
    }

private:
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
