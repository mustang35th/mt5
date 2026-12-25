//+------------------------------------------------------------------+
//|                                             MarkerPriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_PRICE_CACHE_MQH
#define MSTNG_DRAW_MARKER_PRICE_CACHE_MQH

#include <Mstng\Draw\Observation\MarkerSeriesState.mqh>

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
        this.markerRateRefreshed = false;
        ArrayFree(this.markerRates);
        this.markerRatesReused = false;
        this.markerRateCount = 0;
        ZeroMemory(this.series);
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
        this.markerRateRefreshed = false;
        if (fromStartTime <= 0 || fromEndTime < fromStartTime) {
            this.markerRateCount = 0;

            return false;
        }

        MarkerSeriesState current;
        current.symbol = fromSymbol;
        current.period = fromPeriod;
        current.startTime = fromStartTime;
        current.endTime = fromEndTime;
        current.lastBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_LASTBAR_DATE);
        current.firstBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_FIRSTDATE);
        current.count = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_BARS_COUNT);
        if (SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_SYNCHRONIZED) == 0) {
            current.count = 0;
        }

        current.tick = GetTickCount64();
        ENUM_MARKER_SERIES_CHANGE change = current.compare(this.series, this.markerRateCount);
        if (change == markerSeriesSame) {
            datetime lastBar = current.lastBar;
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

        // 期限切れだけの場合も価格は全件読み直す。時刻列が変わった場合は座標を引き継がない。
        datetime priorTimes[];
        int priorCount = this.markerRateCount;
        bool verify = change == markerSeriesExpired && priorCount >= 3
            && ArrayResize(priorTimes, priorCount) == priorCount;
        if (verify) {
            for (int i = 0; i < priorCount; i++) {
                priorTimes[i] = this.markerRates[i].time;
            }
        }

        this.markerRateCount = 0;
        int copied = CopyRates(fromSymbol, fromPeriod, fromStartTime, fromEndTime, this.markerRates);
        if (copied <= 0 || copied > ArraySize(this.markerRates)) {
            return false;
        }

        this.markerRateRefreshed = verify && copied == priorCount;
        if (this.markerRateRefreshed) {
            for (int i = 0; i < copied; i++) {
                if (priorTimes[i] != this.markerRates[i].time) {
                    this.markerRateRefreshed = false;
                    break;
                }
            }
        }

        this.markerRateAdvanced = change == markerSeriesAdvanced
            && iTime(fromSymbol, fromPeriod, 1) == this.series.lastBar;
        this.markerRateOverlap = change == markerSeriesOverlap;
        this.markerRateCount = copied;
        this.series = current;

        return true;
    }

    /**
     * 期限切れ後に時刻列が一致し、座標の再検証が必要かを返す。
     */
    bool hasRefreshed() { return this.markerRateRefreshed; }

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
    bool canReusePositions() {
        return this.isSeriesReused() || this.markerRateOverlap || this.markerRateAdvanced || this.markerRateRefreshed;
    }

    /**
     * 前回描画した範囲でマーカーの基準価格を維持できる場合だけtrue。
     */
    bool canKeepLows(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod) {
        return this.markerRateCount > 0
            && this.prepare(fromSymbol, fromPeriod, this.series.startTime, this.series.endTime, true);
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

    /** 定期再取得前後で全バーの時刻が一致した状態 */
    bool markerRateRefreshed;

    /** 今回取得できたチャート足の本数。取得失敗時は0。 */
    int markerRateCount;

    /** 最後に価格を全件取得したときの系列。 */
    MarkerSeriesState series;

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
