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

    /** 描画先のサブ画面検索。 */
    CurrencyStrengthHistoryCost window;

    /** 順位差の塗り。 */
    CurrencyStrengthHistoryCost fill;

    /** 状態パネル。 */
    CurrencyStrengthHistoryCost panel;

    /** 順位文字。 */
    CurrencyStrengthHistoryCost labels;

    /** 再描画要求の反映。 */
    CurrencyStrengthHistoryCost flush;

    /** 同一チャートからの順位取得回数。 */
    uint shared;

    /**
     * 共通項目と表示固有の計測を開始する。
     */
    void reset() {
        this.resetHistory();
        ZeroMemory(this.checks);
        ZeroMemory(this.window);
        ZeroMemory(this.fill);
        ZeroMemory(this.panel);
        ZeroMemory(this.labels);
        ZeroMemory(this.flush);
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
            " failures=%u missing=%u deferred=%u unchanged=%u shared=%u"
            " fill=%s panel=%s labels=%s flush=%s window=%s",
            fromTitle, now - this.started, this.history.summary(), this.buffers.summary(),
            this.display.summary(), this.checks.summary(), this.failures, this.missing, this.deferred,
            this.unchanged, this.shared, this.fill.summary(), this.panel.summary(),
            this.labels.summary(), this.flush.summary(), this.window.summary()));
        this.reset();
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_DELTA_TIMING_MQH
