//+------------------------------------------------------------------+
//|                                           ElliotFitRateCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_RATE_CACHE_MQH
#define MSTNG_ELLIOT_FIT_RATE_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Chart\ElliotFitChartRange.mqh>
#include <Mstng\Draw\Chart\ElliotFitRetryState.mqh>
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
        this.invalidateRates();
    }

    /**
     * 価格履歴の再計算後は同じ最新足でも確定足の範囲を取得し直す。
     */
    void invalidateRates() {
        this.rangeBar = 0;
        this.leftTime = 0;
        this.nextLeftTime = 0;
        this.retry.resume();
    }

    /**
     * 全件取得時の左端時刻を返す。未取得または過去へスクロール中は0。
     */
    datetime getLeftTime() {
        return this.leftTime;
    }

    /**
     * 全件取得した価格範囲が60秒以内の場合true。右端の差分取得では期限を延長しない。
     */
    bool hasFreshRange() {
        ulong now = GetTickCount64();

        return this.rangeBar > 0 && now >= this.rangeTick && now - this.rangeTick < 60000;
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
        if (fromRightVisibleBar < 0 || fromFirstVisibleBar < fromRightVisibleBar) {
            return false;
        }

        // 履歴総数が端末の参照上限を超える場合がある。部分取得で価格軸を切り詰めない。
        long maxBars = TerminalInfoInteger(TERMINAL_MAXBARS);
        if (maxBars > 0 && fromFirstVisibleBar >= maxBars && !Util::isStrategyTester()) {
            this.invalidateRates();

            return ElliotFitChartRange::request(fromRightVisibleBar, fromFirstVisibleBar, toPriceMin, toPriceMax);
        }

        ElliotFitChartRange::clear();
        int count = fromFirstVisibleBar - fromRightVisibleBar + 1;

        // 右端の足は毎回取得し、残りの確定足は同じ表示範囲で最大60秒間再利用する。
        ulong now = GetTickCount64();
        if (this.retry.shouldWait(fromMarketContext, fromRightVisibleBar, count, now)) {
            return false;
        }

        MqlRates rates[];
        if (this.tryReuseCurrentBar(fromMarketContext, fromRightVisibleBar, count, now, rates, toPriceMin, toPriceMax)) {
            return true;
        }

        return this.loadFullRange(fromLogger, fromMarketContext, fromRightVisibleBar, count, now, rates,
            toPriceMin, toPriceMax);
    }

private:
    /** 表示右端の足の開始時刻。 */
    datetime rangeBar;

    /** 全件取得できた表示範囲の左端時刻。取得不足は0。 */
    datetime leftTime;

    /** 表示が1本進んだ場合の新しい左端。差分更新済みまたは利用不可なら0。 */
    datetime nextLeftTime;

    /** 両端を除いた最安値。 */
    double innerLow;

    /** 両端を除いた最高値。 */
    double innerHigh;

    /** 表示右端のシフト。 */
    int rangeRight;

    /** 右端を含む表示範囲の本数。 */
    int rangeCount;

    /** 確定足だけの安値。 */
    double closedLow;

    /** 確定足だけの高値。 */
    double closedHigh;

    /** 同じ足でも価格履歴を定期確認するための取得時刻。 */
    ulong rangeTick;

    /** 価格取得の失敗と再試行期限。 */
    ElliotFitRetryState retry;

    /**
     * 同じ表示範囲で右端だけを再取得し、足が進んだ場合は差分更新を試す。
     */
    bool tryReuseCurrentBar(MarketContext &fromMarketContext, int fromRightVisibleBar, int count, ulong now,
            MqlRates &rates[], double &toPriceMin, double &toPriceMax) {
        if (this.rangeBar <= 0 || fromRightVisibleBar != this.rangeRight || count != this.rangeCount
                || now < this.rangeTick || now - this.rangeTick >= 60000
                || DrawSyncTiming::copyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame,
                    fromRightVisibleBar, 1, rates) != 1 || !this.validRate(rates[0])) {
            return false;
        }

        if (rates[0].time != this.rangeBar) {
            return this.tryAdvanceOneBar(fromMarketContext, rates, toPriceMin, toPriceMax);
        }

        toPriceMin = MathMin(this.closedLow, rates[0].low);
        toPriceMax = MathMax(this.closedHigh, rates[0].high);

        return true;
    }

    /**
     * 直前の右端が確定したことを確認して両端を入れ替える。取得期限は延長しない。
     */
    bool tryAdvanceOneBar(MarketContext &fromMarketContext, MqlRates &rates[],
            double &toPriceMin, double &toPriceMax) {
        if (this.nextLeftTime <= 0 || rates[0].time <= this.rangeBar
                || DrawSyncTiming::copyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame,
                    0, 2, rates) != 2 || rates[0].time != this.rangeBar || rates[1].time <= this.rangeBar
                || !this.validRate(rates[0]) || !this.validRate(rates[1])) {
            return false;
        }

        this.closedLow = MathMin(this.innerLow, rates[0].low);
        this.closedHigh = MathMax(this.innerHigh, rates[0].high);
        this.rangeBar = rates[1].time;
        this.leftTime = this.nextLeftTime;
        this.nextLeftTime = 0;
        toPriceMin = MathMin(this.closedLow, rates[1].low);
        toPriceMax = MathMax(this.closedHigh, rates[1].high);

        return true;
    }

    /**
     * 表示範囲を再取得し、有効な価格を集計する。全件揃った場合のみ再利用を許可する。
     */
    bool loadFullRange(Logger &fromLogger, MarketContext &fromMarketContext, int fromRightVisibleBar,
            int count, ulong now, MqlRates &rates[], double &toPriceMin, double &toPriceMax) {
        this.invalidateRates();
        ResetLastError();
        int copiedCount = DrawSyncTiming::copyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame,
            fromRightVisibleBar, count, rates);
        if (copiedCount <= 0) {
            int errorCode = GetLastError();
            this.retry.recordFailure(fromLogger, fromMarketContext, fromRightVisibleBar, count, errorCode, now);

            return false;
        }

        this.retry.recordSuccess(fromLogger, copiedCount);

        bool isRateFound = false;
        bool complete = copiedCount == count && count > 1
            && (fromRightVisibleBar == 0 || !Util::isStrategyTester());
        for (int i = 0; i < copiedCount; i++) {
            if (!this.validRate(rates[i])) {
                complete = false;
                continue;
            }

            // 右端の更新と左端の脱落に備え、両端を除いた価格範囲を別に保持する。
            if (complete && fromRightVisibleBar == 0 && i > 0 && i < copiedCount - 1) {
                if (i == 1) {
                    this.innerLow = rates[i].low;
                    this.innerHigh = rates[i].high;
                } else {
                    this.innerLow = MathMin(this.innerLow, rates[i].low);
                    this.innerHigh = MathMax(this.innerHigh, rates[i].high);
                }
            }

            if (complete && i == copiedCount - 1 && rates[i].time > rates[0].time && rates[0].time > 0) {
                this.storeClosedRange(rates, count, fromRightVisibleBar, now, toPriceMin, toPriceMax);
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

    /**
     * 古い足から順に集計し、右端を含める直前の確定足の範囲を保存する。
     */
    void storeClosedRange(const MqlRates &rates[], int count, int fromRightVisibleBar, ulong now,
            double fromLow, double fromHigh) {
        this.closedLow = fromLow;
        this.closedHigh = fromHigh;
        this.rangeBar = rates[count - 1].time;
        this.rangeRight = fromRightVisibleBar;
        this.leftTime = rates[0].time;
        this.rangeCount = count;
        this.rangeTick = now;
        if (fromRightVisibleBar == 0 && count > 2 && !Util::isStrategyTester()
                && rates[1].time > this.leftTime && rates[1].time < this.rangeBar) {
            this.nextLeftTime = rates[1].time;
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
