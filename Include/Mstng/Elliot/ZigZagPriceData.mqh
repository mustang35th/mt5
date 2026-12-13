//+------------------------------------------------------------------+
//|                                              ZigZagPriceData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ZIGZAG_PRICE_DATA_MQH
#define MSTNG_ELLIOT_ZIGZAG_PRICE_DATA_MQH

#include <Mstng\Common\MarketContext.mqh>

/**
 * 1回の時間足別波動分析で共有する価格系列。
 * ZigZag計算・補完・補正が同じ取得範囲を再利用し、分析をまたいで保持しない。
 */
class ZigZagPriceData {
public:
    /**
     * 未取得状態で初期化する。
     */
    ZigZagPriceData() {
        this.clear();
    }

    /**
     * 前回の系列と取得状態を破棄する。
     */
    void clear() {
        ArrayFree(this.rates);
        this.loadedCount = 0;
        this.availableBars = 0;
    }

    /**
     * 高値・安値・時刻を同時に取得する。正の部分取得は既存ZigZagと同様に許容する。
     * @return 有効な取得本数。失敗時は0。
     */
    int load(MarketContext &fromMarketContext, int fromCount) {
        this.clear();
        this.marketContext = fromMarketContext;
        if (fromCount <= 0 || !ArraySetAsSeries(this.rates, true)) {
            return 0;
        }

        datetime barTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        int copied = CopyRates(this.marketContext.symbolName, this.marketContext.timeFrame, 0, fromCount, this.rates);
        if (copied <= 0 || barTime <= 0) {
            this.clear();

            return 0;
        }

        this.loadedCount = copied;
        this.availableBars = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        if (this.rates[0].time != barTime || !this.isCurrent()) {
            this.clear();

            return 0;
        }

        for (int i = 0; i < copied; i++) {
            if (this.rates[i].time <= 0 || (i > 0 && this.rates[i].time >= this.rates[i - 1].time)) {
                this.clear();

                return 0;
            }
        }

        return copied;
    }

    /**
     * 共有対象の銘柄・時間足と一致するか確認する。
     */
    bool matches(MarketContext &fromMarketContext) {
        return this.loadedCount > 0 && this.marketContext.symbolName == fromMarketContext.symbolName
            && this.marketContext.timeFrame == fromMarketContext.timeFrame;
    }

    /**
     * 新足や履歴本数の変化でシフトが変わっていないか、処理の境界で確認する。
     */
    bool isCurrent() {
        return this.loadedCount > 0 && this.availableBars > 0
            && iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0) == this.rates[0].time
            && Bars(this.marketContext.symbolName, this.marketContext.timeFrame) == this.availableBars;
    }

    /**
     * 指定範囲が取得済み系列に収まるか確認する。
     */
    bool hasRange(int fromStart, int fromCount) {
        return fromStart >= 0 && fromCount > 0 && fromStart < this.loadedCount
            && fromCount <= this.loadedCount - fromStart;
    }

    /**
     * 高値または安値を呼出側の配列方向に合わせてコピーする。
     * @return コピー本数。範囲不足・確保失敗時は-1。
     */
    int copyPrices(bool fromIsHigh, int fromStart, int fromCount, double &fromPrices[]) {
        if (!this.hasRange(fromStart, fromCount) || ArrayResize(fromPrices, fromCount) != fromCount) {
            return -1;
        }

        bool asSeries = ArrayGetAsSeries(fromPrices);
        for (int i = 0; i < fromCount; i++) {
            int target = fromCount - 1 - i;
            if (asSeries) {
                target = i;
            }

            if (fromIsHigh) {
                fromPrices[target] = this.rates[fromStart + i].high;
            } else {
                fromPrices[target] = this.rates[fromStart + i].low;
            }
        }

        return fromCount;
    }

    /**
     * 時刻を呼出側の配列方向に合わせてコピーする。
     */
    int copyTimes(int fromCount, datetime &fromTimes[]) {
        if (!this.hasRange(0, fromCount) || ArrayResize(fromTimes, fromCount) != fromCount) {
            return -1;
        }

        bool asSeries = ArrayGetAsSeries(fromTimes);
        for (int i = 0; i < fromCount; i++) {
            int target = fromCount - 1 - i;
            if (asSeries) {
                target = i;
            }

            fromTimes[target] = this.rates[i].time;
        }

        return fromCount;
    }

    /**
     * シフト位置の足時刻を返す。取得範囲外は0。
     */
    datetime getTime(int fromShift) {
        if (!this.hasRange(fromShift, 1)) {
            return 0;
        }

        return this.rates[fromShift].time;
    }

private:
    /** この分析だけが所有する価格系列。添字0が最新足。 */
    MqlRates rates[];

    /** 取得対象の市場。 */
    MarketContext marketContext;

    /** 有効な取得本数。 */
    int loadedCount;

    /** 取得直後の履歴本数。 */
    int availableBars;
};

#endif
