//+------------------------------------------------------------------+
//|                               CurrencyStrengthPairRankTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PAIR_RANK_TIMING_MQH
#define MSTNG_CURRENCY_STRENGTH_PAIR_RANK_TIMING_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTimingBase.mqh>

/**
 * ペア順位の更新とイベント別の表示時間を通常チャートで集計する。
 */
class CurrencyStrengthPairRankTiming : public CurrencyStrengthHistoryTimingBase {
public:
    /** 定期的な表示確認。 */
    CurrencyStrengthHistoryCost timer;

    /** 画面変更時の再配置。 */
    CurrencyStrengthHistoryCost viewport;

    /**
     * 5分間の集計を開始する。
     */
    void reset() {
        this.resetHistory();
        ZeroMemory(this.timer);
        ZeroMemory(this.viewport);
    }

    /**
     * 終了時には5分未満の集計も出力する。
     */
    void report(Logger &fromLogger, const string fromTitle, const bool fromForce) {
        ulong now = GetTickCount64();
        if (!this.shouldReport(now, fromForce)) {
            return;
        }

        fromLogger.info(__FUNCTION__, StringFormat(
            "pairRank %s elapsedMs=%I64u count/totalUs/maxUs history=%s buffers=%s display=%s"
            " timer=%s viewport=%s failures=%u missing=%u",
            fromTitle, now - this.started, this.history.summary(), this.buffers.summary(),
            this.display.summary(), this.timer.summary(), this.viewport.summary(), this.failures, this.missing));
        this.reset();
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PAIR_RANK_TIMING_MQH
