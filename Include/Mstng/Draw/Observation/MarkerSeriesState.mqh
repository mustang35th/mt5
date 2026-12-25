//+------------------------------------------------------------------+
//|                                            MarkerSeriesState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MARKER_SERIES_STATE_MQH
#define MSTNG_MARKER_SERIES_STATE_MQH

/**
 * マーカー用価格と座標の再利用範囲。
 */
enum ENUM_MARKER_SERIES_CHANGE {
    markerSeriesInvalid,
    markerSeriesChanged,
    markerSeriesSame,
    markerSeriesOverlap,
    markerSeriesAdvanced,
    markerSeriesExpired
};

/**
 * 価格取得前の系列情報を保持し、価格と座標の再利用可否を判定する。
 */
struct MarkerSeriesState {
    /** 価格取得時の銘柄。 */
    string symbol;

    /** 価格取得時の時間足。 */
    ENUM_TIMEFRAMES period;

    /** 取得開始時刻。 */
    datetime startTime;

    /** 取得終了時刻。 */
    datetime endTime;

    /** 系列の先頭足。 */
    datetime firstBar;

    /** 系列の最新足。 */
    datetime lastBar;

    /** 同期済みの系列本数。未同期時は0。 */
    long count;

    /** 全体取得前の単調増加ミリ秒。 */
    ulong tick;

    /**
     * 同期状況、履歴の同一性、取得範囲と更新期限を照合する。
     */
    ENUM_MARKER_SERIES_CHANGE compare(const MarkerSeriesState &fromPrevious, const int fromCachedCount) const {
        if (this.lastBar <= 0 || this.firstBar <= 0 || this.count <= 0) {
            return markerSeriesInvalid;
        }

        if (fromCachedCount <= 0 || this.symbol != fromPrevious.symbol || this.period != fromPrevious.period
                || this.firstBar != fromPrevious.firstBar || fromPrevious.count <= 0
                || fromPrevious.startTime > this.endTime || fromPrevious.endTime < this.startTime) {
            return markerSeriesChanged;
        }

        if (this.count == fromPrevious.count + 1 && this.lastBar > fromPrevious.lastBar
                && this.lastBar - fromPrevious.lastBar == PeriodSeconds(this.period)) {
            return markerSeriesAdvanced;
        }

        if (this.lastBar != fromPrevious.lastBar || this.count != fromPrevious.count
                || this.tick < fromPrevious.tick) {
            return markerSeriesChanged;
        }

        if (this.tick - fromPrevious.tick >= 60000) {
            if (this.startTime == fromPrevious.startTime && this.endTime == fromPrevious.endTime) {
                return markerSeriesExpired;
            }

            return markerSeriesChanged;
        }

        if (this.startTime != fromPrevious.startTime || this.endTime != fromPrevious.endTime) {
            return markerSeriesOverlap;
        }

        return markerSeriesSame;
    }
};

#endif // MSTNG_MARKER_SERIES_STATE_MQH
