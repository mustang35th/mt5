//+------------------------------------------------------------------+
//|                                             MarkerPriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_PRICE_CACHE_MQH
#define MSTNG_DRAW_MARKER_PRICE_CACHE_MQH

/**
 * マーカー配置用のチャート価格を保持し、範囲・系列の変更時に取り直す。
 * 未確定足は毎回更新し、保存観測や描画オブジェクトには依存しない。
 */
class MarkerPriceCache {
public:
    /**
     * 価格を保持しない状態で初期化する。
     */
    MarkerPriceCache() {
        this.clear();
        ArraySetAsSeries(this.markerRates, false);
    }

    /**
     * 保持価格と再利用条件を解除する。
     */
    void clear() {
        this.markerRateOverlap = false;
        this.markerRateAdvanced = false;
        ArrayFree(this.markerRates);
        this.markerRatesReused = false;
        this.markerRateCount = 0;
        this.markerRateSymbol = "";
        this.markerRatePeriod = PERIOD_CURRENT;
        this.markerRateStart = 0;
        this.markerRateEnd = 0;
        this.markerRateLastBar = 0;
        this.markerRateFirstBar = 0;
        this.markerRateSeriesCount = 0;
        this.markerRateRefreshTick = 0;
    }

    /**
     * 同じ範囲・系列は再利用し、含まれる未確定足だけを取り直す。
     * 系列変更・60秒経過時は全体を更新する。取得失敗時は前回値を使用しない。
     * @param fromCheckOnly trueの場合は再取得せず、保持中の系列と未確定足の安値が同じかだけを返す。
     * @param fromStartTime 必要なチャート足の開始時刻。
     * @param fromEndTime 必要なチャート足の終了時刻。範囲に含める。
     * @return 指定範囲の価格を1本以上取得できた場合true。
     */
    bool prepare(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod,
            const datetime fromStartTime, const datetime fromEndTime, const bool fromCheckOnly = false) {
        this.markerRatesReused = false;
        this.markerRateOverlap = false;
        this.markerRateAdvanced = false;
        if (fromStartTime <= 0 || fromEndTime < fromStartTime) {
            this.markerRateCount = 0;

            return false;
        }

        datetime lastBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_LASTBAR_DATE);
        datetime firstBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_FIRSTDATE);
        long seriesCount = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_BARS_COUNT);
        bool synchronized = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_SYNCHRONIZED) != 0;
        ulong currentTick = GetTickCount64();
        bool sameHistory = synchronized && lastBar > 0 && firstBar > 0 && seriesCount > 0
            && this.markerRateCount > 0 && this.markerRateSymbol == fromSymbol
            && this.markerRatePeriod == fromPeriod
            && this.markerRateFirstBar == firstBar && this.markerRateSeriesCount > 0;
        bool sameSeries = sameHistory && this.markerRateLastBar == lastBar
            && this.markerRateSeriesCount == seriesCount
            && currentTick >= this.markerRateRefreshTick
            && currentTick - this.markerRateRefreshTick < 60000;
        if (sameSeries && this.markerRateStart == fromStartTime && this.markerRateEnd == fromEndTime) {
            if (lastBar >= fromStartTime && lastBar <= fromEndTime) {
                int rateIndex = this.findMarkerRateIndex(lastBar);
                if (rateIndex >= 0) {
                    MqlRates latestRate[1];
                    if (CopyRates(fromSymbol, fromPeriod, lastBar, 1, latestRate) != 1
                            || latestRate[0].time != lastBar) {
                        this.markerRateCount = 0;

                        return false;
                    }

                    if (fromCheckOnly) {
                        return this.markerRates[rateIndex].low == latestRate[0].low;
                    }

                    this.markerRates[rateIndex] = latestRate[0];
                    this.markerRatesReused = true;

                    return true;
                }
                // 前回取得時に最新足が不足していた場合は、範囲全体を取り直す。
            } else {
                this.markerRatesReused = true;

                return true;
            }
        }

        if (fromCheckOnly) {
            return false;
        }

        this.markerRateCount = 0;
        int copied = CopyRates(fromSymbol, fromPeriod, fromStartTime, fromEndTime, this.markerRates);
        if (copied <= 0 || copied > ArraySize(this.markerRates)) {
            return false;
        }

        // 価格は全件再取得し、連続する新規足のみ座標の候補を残す。
        this.markerRateAdvanced = sameHistory && seriesCount == this.markerRateSeriesCount + 1
            && lastBar > this.markerRateLastBar && lastBar - this.markerRateLastBar == PeriodSeconds(fromPeriod)
            && this.markerRateStart <= fromEndTime && this.markerRateEnd >= fromStartTime
            && iTime(fromSymbol, fromPeriod, 1) == this.markerRateLastBar;
        this.markerRateOverlap = sameSeries && this.markerRateStart <= fromEndTime && this.markerRateEnd >= fromStartTime
            && (this.markerRateStart != fromStartTime || this.markerRateEnd != fromEndTime);
        this.markerRateCount = copied;
        this.markerRateSymbol = fromSymbol;
        this.markerRatePeriod = fromPeriod;
        this.markerRateStart = fromStartTime;
        this.markerRateEnd = fromEndTime;
        this.markerRateLastBar = lastBar;
        this.markerRateFirstBar = firstBar;
        this.markerRateSeriesCount = seriesCount;
        this.markerRateRefreshTick = currentTick;
        if (!synchronized) {
            this.markerRateSeriesCount = 0;
        }

        return true;
    }

    /**
     * 連続した1本の追加で座標の再検証が必要かを返す。
     */
    bool hasAdvanced() { return this.markerRateAdvanced; }

    /**
     * 前回の価格系列を再利用した場合だけtrue。最新足だけの更新を含む。
     */
    bool isSeriesReused() { return this.markerRatesReused; }

    /**
     * 同じ系列内の再利用・範囲変更時だけ時刻と安値による座標照合を許可する。
     */
    bool canReusePositions() { return this.isSeriesReused() || this.markerRateOverlap || this.markerRateAdvanced; }

    /**
     * 前回描画した範囲でマーカーの基準価格を維持できる場合だけtrue。
     */
    bool canKeepLows(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod) {
        return this.markerRateCount > 0
            && this.prepare(fromSymbol, fromPeriod, this.markerRateStart, this.markerRateEnd, true);
    }

    /**
     * 完全一致する時刻の安値を返す。履歴の隙間を近隣足で補わない。
     * @param fromLow 取得した安値。見つからない場合は0。
     * @return 対応する足を保持している場合true。
     */
    bool getLow(const datetime fromTime, double &fromLow) {
        fromLow = 0.0;
        int rateIndex = this.findMarkerRateIndex(fromTime);
        if (rateIndex < 0) {
            return false;
        }

        fromLow = this.markerRates[rateIndex].low;

        return true;
    }

private:
    /** 描画内で共有するチャート足の時刻・安値。古い足から格納する。 */
    MqlRates markerRates[];

    /** 今回の準備で価格系列を再利用した場合true。 */
    bool markerRatesReused;

    /** 同じ履歴で価格取得範囲を変更し、前回と重なる期間がある場合true。 */
    bool markerRateOverlap;

    /** 直前の系列に連続する新規足を検出したか。 */
    bool markerRateAdvanced;

    /** 今回取得できたチャート足の本数。取得失敗時は0。 */
    int markerRateCount;

    /** 価格取得時の銘柄。 */
    string markerRateSymbol;

    /** 価格取得時の時間足。 */
    ENUM_TIMEFRAMES markerRatePeriod;

    /** 価格取得範囲の開始時刻。 */
    datetime markerRateStart;

    /** 価格取得範囲の終了時刻。 */
    datetime markerRateEnd;

    /** 全体取得前の系列最新足時刻。新足と巻戻りを検知する。 */
    datetime markerRateLastBar;

    /** 全体取得前の系列先頭時刻。 */
    datetime markerRateFirstBar;

    /** 全体取得前の系列本数。履歴追加・削除を検知する。 */
    long markerRateSeriesCount;

    /** 全体取得時の単調増加ミリ秒。履歴修正を定期的に取り直す。 */
    ulong markerRateRefreshTick;

    /**
     * 昇順の価格配列から完全一致する足を二分探索する。
     */
    int findMarkerRateIndex(const datetime fromTime) {
        int left = 0;
        int right = this.markerRateCount - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            if (this.markerRates[middle].time == fromTime) {
                return middle;
            }
            if (this.markerRates[middle].time < fromTime) {
                left = middle + 1;
            } else {
                right = middle - 1;
            }
        }

        return -1;
    }
};

#endif // MSTNG_DRAW_MARKER_PRICE_CACHE_MQH
