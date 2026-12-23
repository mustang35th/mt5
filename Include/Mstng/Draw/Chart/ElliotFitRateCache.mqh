//+------------------------------------------------------------------+
//|                                           ElliotFitRateCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_RATE_CACHE_MQH
#define MSTNG_ELLIOT_FIT_RATE_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 上下FITで参照する確定足の価格範囲と表示左端を保持する。
 * 未確定足の価格は再利用せず、毎回読み直す。
 */
class ElliotFitRateCache {
public:
    /**
     * 初回の読込は待たずに実行する。
     */
    ElliotFitRateCache() {
        this.failureCount = 0;
        this.invalidateRates();
    }

    /**
     * 価格履歴の再計算後は同じ最新足でも確定足の範囲を取得し直す。
     */
    void invalidateRates() {
        this.rangeBar = 0;
        this.leftTime = 0;
        this.retryTick = 0;
    }

    /**
     * 全件取得時の左端時刻を返す。未取得または過去へスクロール中は0。
     */
    datetime getLeftTime() {
        return this.leftTime;
    }

    /**
     * 画面内ローソク足の高値・安値を取得する。
     *
     * @param fromLogger 価格取得失敗の出力先
     * @param fromMarketContext 対象市場コンテキスト
     * @param fromRightVisibleBar 右端表示バー
     * @param fromFirstVisibleBar 左端表示バー
     * @param toPriceMin 最安値
     * @param toPriceMax 最高値
     * @return 取得できた場合true
     */
    bool getVisibleRateRange(
            Logger &fromLogger,
            MarketContext &fromMarketContext,
            int fromRightVisibleBar,
            int fromFirstVisibleBar,
            double &toPriceMin,
            double &toPriceMax
    ) {
        int count = fromFirstVisibleBar - fromRightVisibleBar + 1;

        if (count <= 0) {
            return false;
        }

        // 画面に最新足がある場合だけ、確定足の範囲を最大60秒間再利用する。
        ulong now = GetTickCount64();
        if (this.failureCount > 0 && this.failedRight == fromRightVisibleBar && this.failedCount == count
                && now < this.retryTick && !Util::isStrategyTester()
                && !this.historyReady(fromMarketContext)) {
            return false;
        }

        MqlRates rates[];
        if (fromRightVisibleBar == 0 && this.rangeBar > 0 && count == this.rangeCount
                && now >= this.rangeTick && now - this.rangeTick < 60000
                && DrawSyncTiming::copyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame,
                    0, 1, rates) == 1 && rates[0].time == this.rangeBar && this.validRate(rates[0])) {
            toPriceMin = MathMin(this.closedLow, rates[0].low);
            toPriceMax = MathMax(this.closedHigh, rates[0].high);

            return true;
        }

        this.invalidateRates();
        ResetLastError();
        int copiedCount = DrawSyncTiming::copyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame,
            fromRightVisibleBar, count, rates);
        if (copiedCount <= 0) {
            int errorCode = GetLastError();
            this.recordFailure(fromLogger, fromMarketContext, fromRightVisibleBar, count, errorCode, now);

            return false;
        }

        if (this.failureCount > 0) {
            fromLogger.info(__FUNCTION__, StringFormat("CopyRates recovered attempts=%d copied=%d",
                this.failureCount, copiedCount));
            this.failureCount = 0;
        }

        bool isRateFound = false;
        bool complete = copiedCount == count && fromRightVisibleBar == 0 && count > 1;
        for (int i = 0; i < copiedCount; i++) {
            if (!this.validRate(rates[i])) {
                complete = false;
                continue;
            }

            // CopyRatesの物理順は古い足から。最新足を含める直前の範囲を保持する。
            if (complete && i == copiedCount - 1 && rates[i].time > rates[0].time && rates[0].time > 0) {
                this.closedLow = toPriceMin;
                this.closedHigh = toPriceMax;
                this.rangeBar = rates[i].time;
                this.leftTime = rates[0].time;
                this.rangeCount = count;
                this.rangeTick = now;
            }

            if (!isRateFound) {
                toPriceMin = rates[i].low;
                toPriceMax = rates[i].high;
                isRateFound = true;

                continue;
            }

            toPriceMin = MathMin(toPriceMin, rates[i].low);
            toPriceMax = MathMax(toPriceMax, rates[i].high);
        }

        return isRateFound;
    }

private:
    /** 確定足の値幅を取得したときの未確定足の開始時刻。 */
    datetime rangeBar;

    /** 全件取得できた表示範囲の左端時刻。取得不足は0。 */
    datetime leftTime;

    /** 最新足を含む表示範囲の本数。 */
    int rangeCount;

    /** 確定足だけの安値。 */
    double closedLow;

    /** 確定足だけの高値。 */
    double closedHigh;

    /** 同じ足でも価格履歴を定期確認するための取得時刻。 */
    ulong rangeTick;

    /** 同じ範囲・原因で連続した失敗回数。 */
    int failureCount;

    /** 失敗した右端のシフト。 */
    int failedRight;

    /** 失敗した要求本数。 */
    int failedCount;

    /** 最後の取得エラー。 */
    int failedError;

    /** 直前の履歴同期状態。 */
    bool failedSync;

    /** 直前の履歴本数。 */
    long failedBars;

    /** 同じ範囲を次に取得できる時刻。 */
    ulong retryTick;

    /**
     * 未同期からの復帰や過去足の追加時は待機を打ち切る。
     */
    bool historyReady(MarketContext &fromMarket) {
        if (!this.failedSync && SeriesInfoInteger(fromMarket.symbolName, fromMarket.timeFrame, SERIES_SYNCHRONIZED) != 0) {
            return true;
        }

        return this.failedBars < this.failedRight + this.failedCount
            && SeriesInfoInteger(fromMarket.symbolName, fromMarket.timeFrame, SERIES_BARS_COUNT) > this.failedBars;
    }

    /**
     * 同じ取得失敗は1秒、5秒、30秒と間隔を延ばし、範囲や原因の変更時だけ詳細を残す。
     */
    void recordFailure(Logger &fromLogger, MarketContext &fromMarket, int fromRight, int fromCount,
            int fromError, ulong fromNow) {
        bool synced = SeriesInfoInteger(fromMarket.symbolName, fromMarket.timeFrame, SERIES_SYNCHRONIZED) != 0;
        long bars = SeriesInfoInteger(fromMarket.symbolName, fromMarket.timeFrame, SERIES_BARS_COUNT);
        if (this.failureCount == 0 || this.failedRight != fromRight || this.failedCount != fromCount
                || this.failedError != fromError || this.failedSync != synced) {
            this.failureCount = 0;
            fromLogger.error(__FUNCTION__, StringFormat(
                "CopyRates failed symbol=%s frame=%s error=%d first=%d right=%d count=%d bars=%I64d synced=%d",
                fromMarket.symbolName, EnumToString(fromMarket.timeFrame), fromError, fromRight + fromCount - 1,
                fromRight, fromCount, bars, (int)synced));
        }

        this.failedRight = fromRight;
        this.failedCount = fromCount;
        this.failedSync = synced;
        this.failedBars = bars;
        this.failedError = fromError;
        this.failureCount++;
        this.retryTick = fromNow + 30000;
        if (this.failureCount == 1) {
            this.retryTick = fromNow + 1000;
        } else if (this.failureCount == 2) {
            this.retryTick = fromNow + 5000;
        }
    }

    /**
     * 価格範囲に含められる足か判定する。
     */
    bool validRate(const MqlRates &fromRate) {
        return MathIsValidNumber(fromRate.low) && MathIsValidNumber(fromRate.high)
            && fromRate.low > 0 && fromRate.high >= fromRate.low;
    }
};

#endif // MSTNG_ELLIOT_FIT_RATE_CACHE_MQH
