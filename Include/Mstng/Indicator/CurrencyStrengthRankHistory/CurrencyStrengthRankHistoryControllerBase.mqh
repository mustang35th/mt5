//+------------------------------------------------------------------+
//|                    CurrencyStrengthRankHistoryControllerBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_BASE_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_BASE_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthRankBuffersBase.mqh>

/**
 * ペアと全通貨の順位履歴で、チャート足と表示範囲の変化に応じた更新を管理する。
 */
class CurrencyStrengthRankHistoryControllerBase {
protected:
    /** 前回の表示期間の開始時刻。 */
    datetime lastDisplayStartM5BarTime;

    /** 最後にバッファを更新したチャート足の開始時刻。 */
    datetime lastCalculatedBarTime;

    /**
     * 初回、履歴再構築、表示範囲が過去へ広がった場合は全件を更新する。
     */
    bool needsFullRefresh(const int fromTotal, const int fromPrevious, const datetime fromStart) const {
        return fromPrevious <= 0 || fromPrevious > fromTotal || this.lastDisplayStartM5BarTime <= 0
            || fromStart < this.lastDisplayStartM5BarTime;
    }

    /**
     * DB更新以外にチャート足の差し替えや表示期間の移動も反映する。
     */
    bool chartChanged(const int fromTotal, const int fromPrevious, const datetime fromBar,
            const datetime fromStart) const {
        return fromBar != this.lastCalculatedBarTime || fromTotal != fromPrevious
            || fromStart != this.lastDisplayStartM5BarTime;
    }

    /**
     * 新しい足と変更範囲を重複なく描画し、期間外へ移った足をクリアする。
     */
    void refreshBuffers(CurrencyStrengthRankBuffersBase &fromBuffers, const int fromTotal,
            const int fromPrevious, const datetime &fromTime[], const datetime fromStart,
            const datetime fromTarget, const bool fromFull, const bool fromChanged, const datetime fromChangedStart) {
        if (fromFull) {
            fromBuffers.fillAllBuffers(fromTotal, fromTime, fromStart, fromTarget);
        } else {
            int updated = fromBuffers.fillNewBars(fromTotal, fromPrevious, fromTime, fromStart, fromTarget);
            if (fromChanged) {
                fromBuffers.fillChangedBuffers(fromTotal, fromTime, fromChangedStart, fromStart, fromTarget, updated);
            }

            fromBuffers.clearExpiredBuffers(fromTotal, fromTime, this.lastDisplayStartM5BarTime, fromStart);
        }

        this.lastDisplayStartM5BarTime = fromStart;
        this.lastCalculatedBarTime = fromTime[0];
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_BASE_MQH
