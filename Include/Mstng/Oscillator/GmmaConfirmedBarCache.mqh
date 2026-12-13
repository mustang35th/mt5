//+------------------------------------------------------------------+
//|                                        GmmaConfirmedBarCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_GMMA_CONFIRMED_BAR_CACHE_MQH
#define MSTNG_GMMA_CONFIRMED_BAR_CACHE_MQH

/**
 * M5確定足のGMMA取得条件。履歴本数・計算済み本数・ハンドルの変更も区別する。
 */
struct GmmaConfirmedBarCacheKey {
    /** 銘柄名。 */
    string symbolName;

    /** M5確定足の開始時刻。 */
    datetime barTime;

    /** 元の計算で取得するEMA本数。 */
    int requestedBars;

    /** 価格履歴本数。 */
    int historyBars;

    /** トレンドの判定上限。 */
    int trendLookback;

    /** クロスの判定上限。 */
    int crossLookback;

    /** EMA30ハンドル。 */
    int ema30Handle;

    /** EMA60ハンドル。 */
    int ema60Handle;

    /** EMA30の計算済み本数。 */
    int ema30Calculated;

    /** EMA60の計算済み本数。 */
    int ema60Calculated;
};

/**
 * M5確定足の継続件数と、その結果を決めたEMA値を保持する。
 * 継続が途切れた境界も比較し、履歴修正時は古い結果を返さない。
 * ハンドルは所有せず、共有プールと同じ寿命で使用する。
 */
class GmmaConfirmedBarCache {
public:
    /**
     * 未取得状態を初期化する。
     */
    GmmaConfirmedBarCache() {
        this.ready = false;
    }

    /**
     * ハンドル解放・再生成時に保存値と確認用配列を破棄する。
     */
    void invalidate() {
        this.ready = false;
        ArrayFree(this.ema30Values);
        ArrayFree(this.ema60Values);
    }

    /**
     * 条件一致時に確認すべきEMA本数を返す。不一致・未取得は0。
     */
    int getProbeCount(const GmmaConfirmedBarCacheKey &fromKey) {
        if (!this.ready || fromKey.barTime <= 0
                || fromKey.symbolName != this.key.symbolName || fromKey.barTime != this.key.barTime
                || fromKey.requestedBars != this.key.requestedBars || fromKey.historyBars != this.key.historyBars
                || fromKey.trendLookback != this.key.trendLookback || fromKey.crossLookback != this.key.crossLookback
                || fromKey.ema30Handle != this.key.ema30Handle || fromKey.ema60Handle != this.key.ema60Handle
                || fromKey.ema30Calculated != this.key.ema30Calculated
                || fromKey.ema60Calculated != this.key.ema60Calculated) {
            return 0;
        }

        return ArraySize(this.ema30Values);
    }

    /**
     * 今回取得したEMA値が境界まで同じ場合だけ保存結果を返す。
     */
    bool read(const double &fromEma30[], const double &fromEma60[],
            int &fromTrendCount, int &fromCrossCount) {
        int count = ArraySize(this.ema30Values);
        if (!this.ready || ArraySize(fromEma30) != count || ArraySize(fromEma60) != count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            if (fromEma30[i] != this.ema30Values[i] || fromEma60[i] != this.ema60Values[i]) {
                return false;
            }
        }

        fromTrendCount = this.trendCount;
        fromCrossCount = this.crossCount;

        return true;
    }

    /**
     * 計算が確定し、判定に必要な値を取得できた結果だけ保存する。
     * 段階取得にも対応し、トレンドは途切れた比較の前後2本を含める。
     */
    void save(const GmmaConfirmedBarCacheKey &fromKey, const double &fromEma30[],
            const double &fromEma60[], const int fromTrendCount, const int fromCrossCount) {
        this.invalidate();
        if (fromKey.barTime <= 0 || fromKey.requestedBars < 2
                || fromKey.ema30Calculated < fromKey.requestedBars + 1
                || fromKey.ema60Calculated < fromKey.requestedBars + 1) {
            return;
        }

        int trendLimit = (int)MathMin(fromKey.trendLookback, fromKey.requestedBars - 1);
        int crossLimit = (int)MathMin(fromKey.crossLookback, fromKey.requestedBars - 1);
        int trendRequired = (int)MathMin(trendLimit + 1, MathAbs(fromTrendCount) + 2);
        int crossRequired = (int)MathMin(crossLimit, MathAbs(fromCrossCount) + 1);
        int count = (int)MathMax(trendRequired, crossRequired);
        if (count < 2 || count > fromKey.requestedBars
                || ArraySize(fromEma30) < count || ArraySize(fromEma60) < count
                || ArrayResize(this.ema30Values, count) != count
                || ArrayResize(this.ema60Values, count) != count) {
            this.invalidate();
            return;
        }

        for (int i = 0; i < count; i++) {
            if (!MathIsValidNumber(fromEma30[i]) || !MathIsValidNumber(fromEma60[i])
                    || fromEma30[i] == EMPTY_VALUE || fromEma60[i] == EMPTY_VALUE) {
                this.invalidate();
                return;
            }

            this.ema30Values[i] = fromEma30[i];
            this.ema60Values[i] = fromEma60[i];
        }

        this.key = fromKey;
        this.trendCount = fromTrendCount;
        this.crossCount = fromCrossCount;
        this.ready = true;
    }

private:
    /** 保存値が利用可能な場合true。 */
    bool ready;

    /** 保存した取得条件。 */
    GmmaConfirmedBarCacheKey key;

    /** 判定に必要なEMA30値。添字0が確定足。 */
    double ema30Values[];

    /** 判定に必要なEMA60値。添字0が確定足。 */
    double ema60Values[];

    /** 符号付きトレンド継続件数。 */
    int trendCount;

    /** 符号付きクロス継続件数。 */
    int crossCount;
};

#endif
