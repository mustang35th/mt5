//+------------------------------------------------------------------+
//|                                     CurrencyStrengthEmaStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_EMA_STORE_MQH
#define MSTNG_CURRENCY_STRENGTH_EMA_STORE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Oscillator\Ema200.mqh>

/**
 * プロバイダー単位で銘柄と時間足別のEMA200を所有する。
 */
class CurrencyStrengthEmaStore {
public:
    /**
     * 所有するEMA200を解放する。
     */
    ~CurrencyStrengthEmaStore() {
        this.clear();
    }

    /**
     * シンボル別EMA200と所有ハンドルをすべて解放する。
     */
    void clear() {
        for (int i = 0; i < ArraySize(this.ema200Values); i++) {
            if (this.ema200Values[i] != NULL) {
                delete this.ema200Values[i];
                this.ema200Values[i] = NULL;
            }
        }

        ArrayResize(this.ema200Values, 0);
        ArrayResize(this.cachedTimes, 0);
    }

protected:
    /** 銘柄・時間足ごとのハンドルと最後に成功した分析値。 */
    Ema200 *ema200Values[];

    /** 同じ添字の分析値を再利用できる確定足時刻。0は未取得。 */
    datetime cachedTimes[];

    /**
     * 銘柄と時間足に対応するEMA200の保持位置を返す。生成失敗時は-1。
     */
    int getOrCreate(const string fromSymbolName, const ENUM_TIMEFRAMES fromFrame) {
        int valueCount = ArraySize(this.ema200Values);

        for (int i = 0; i < valueCount; i++) {
            if (this.ema200Values[i] != NULL
                    && this.ema200Values[i].marketContext.symbolName
                        == fromSymbolName
                    && this.ema200Values[i].marketContext.timeFrame == fromFrame) {
                return i;
            }
        }

        MarketContext context(fromSymbolName, fromFrame);
        Ema200 *ema200 = new Ema200(context);

        if (ema200 == NULL) {
            return -1;
        }

        if (ArrayResize(this.cachedTimes, valueCount + 1) != valueCount + 1
                || ArrayResize(this.ema200Values, valueCount + 1) != valueCount + 1) {
            delete ema200;

            return -1;
        }

        this.ema200Values[valueCount] = ema200;
        this.cachedTimes[valueCount] = 0;

        return valueCount;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_EMA_STORE_MQH
