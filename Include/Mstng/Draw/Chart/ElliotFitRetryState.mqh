//+------------------------------------------------------------------+
//|                                          ElliotFitRetryState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_RETRY_STATE_MQH
#define MSTNG_ELLIOT_FIT_RETRY_STATE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 上下FITの価格取得を再試行する時刻と同一エラーの出力を管理する。
 */
class ElliotFitRetryState {
public:
    /**
     * 初回の取得は待機しない。
     */
    ElliotFitRetryState() {
        this.failureCount = 0;
        this.retryTick = 0;
    }

    /**
     * 手動操作と価格履歴の再計算では待機だけを解除する。
     */
    void resume() {
        this.retryTick = 0;
    }

    /**
     * 同じ範囲の履歴が未準備の間だけ再取得を保留する。
     */
    bool shouldWait(MarketContext &fromMarketContext, int fromRightVisibleBar, int fromCount, ulong fromNow) {
        return this.failureCount > 0 && this.failedRight == fromRightVisibleBar && this.failedCount == fromCount
                && fromNow < this.retryTick && !Util::isStrategyTester()
                && !this.historyReady(fromMarketContext);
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
     * 回復時だけ直前の連続失敗回数を報告する。
     */
    void recordSuccess(Logger &fromLogger, int fromCopiedCount) {
        if (this.failureCount > 0) {
            fromLogger.info(__FUNCTION__, StringFormat("CopyRates recovered attempts=%d copied=%d",
                this.failureCount, fromCopiedCount));
            this.failureCount = 0;
        }
    }

private:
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
};

#endif // MSTNG_ELLIOT_FIT_RETRY_STATE_MQH
