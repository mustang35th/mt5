//+------------------------------------------------------------------+
//|                              CurrencyStrengthRankDeltaTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_DELTA_TIMING_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_DELTA_TIMING_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTimingBase.mqh>

/**
 * 順位履歴の共通計測に表示固有の統計を追加する。
 */
class CurrencyStrengthRankDeltaTiming : public CurrencyStrengthHistoryTimingBase {
public:
    /** 順位文字の定期巡回。 */
    CurrencyStrengthHistoryCost checks;

    /** 同一チャートからの順位取得回数。 */
    uint shared;

    /**
     * 共通項目と表示固有の計測を開始する。
     */
    void reset() {
        this.resetHistory();
        ZeroMemory(this.checks);
        this.shared = 0;
    }

    /**
     * 終了時には5分未満の計測結果も出力する。
     */
    void report(Logger &fromLogger, const string fromTitle, const bool fromForce) {
        ulong now = GetTickCount64();
        if (!this.shouldReport(now, fromForce)) {
            return;
        }

        fromLogger.info(__FUNCTION__, StringFormat(
            "rankGap %s elapsedMs=%I64u count/totalUs/maxUs history=%s buffers=%s display=%s checks=%s"
            " failures=%u missing=%u deferred=%u unchanged=%u shared=%u",
            fromTitle, now - this.started, this.history.summary(), this.buffers.summary(),
            this.display.summary(), this.checks.summary(), this.failures, this.missing, this.deferred,
            this.unchanged, this.shared));
        this.reset();
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_DELTA_TIMING_MQH
