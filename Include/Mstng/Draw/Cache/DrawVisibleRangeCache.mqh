//+------------------------------------------------------------------+
//|                                        DrawVisibleRangeCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_VISIBLE_RANGE_CACHE_MQH
#define MSTNG_DRAW_VISIBLE_RANGE_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>

/** 前面で表示範囲を再利用できる時間（ミリ秒）。 */
const ulong drawVisibleRangeFrontMs = 15000;

/** 背面で表示範囲を再利用できる時間（ミリ秒）。 */
const ulong drawVisibleRangeBackgroundMs = 60000;

/**
 * メイン窓の先頭足と可視本数を組で管理する。
 * 同じ描画では片方だけでも再利用し、描画をまたぐ場合は両方の取得成功を必要とする。
 */
class DrawVisibleRangeCache {
public:
    /**
     * 先頭足ゼロと未取得を初回の参照から区別する。
     */
    DrawVisibleRangeCache() {
        this.reset();
    }

    /**
     * 初期化時や再利用設定の切替時に、比較元の時系列も破棄する。
     */
    void reset() {
        this.seriesTime = 0;
        this.seriesCount = 0;
        this.clear();
    }

    /**
     * 新規足や履歴の再取得を検出し、表示設定の破棄も必要な場合にtrueを返す。
     */
    bool observeSeries(const datetime fromBar, const int fromCount, const int fromPrevious) {
        if (fromPrevious > 0 && fromBar > 0 && fromCount > 0
                && this.seriesTime == fromBar && this.seriesCount == fromCount) {
            return false;
        }

        this.seriesTime = fromBar;
        this.seriesCount = fromCount;
        this.clear();

        return true;
    }

    /**
     * スクロールや画面サイズの変更時は、時系列を残して表示範囲だけを破棄する。
     */
    void clear() {
        this.first = -1;
        this.visible = 0;
        this.captured = 0;
        this.retained = false;
    }

    /**
     * 表示設定の有効期限を決めるため、どちらの値も未取得かを返す。
     */
    bool isEmpty() const {
        return this.first < 0 && this.visible == 0;
    }

    /**
     * 前面・背面の期限内に取得した組だけを引き継ぐ。参照では期限を延長しない。
     */
    void retain(const ulong fromNow) {
        ulong limit = drawVisibleRangeFrontMs;
        if (DrawChartActivity::isBackground()) {
            limit = drawVisibleRangeBackgroundMs;
        }

        if (this.first < 0 || this.visible == 0 || this.seriesTime <= 0 || this.seriesCount <= 0
                || fromNow < this.captured || fromNow - this.captured >= limit) {
            this.clear();

            return;
        }

        this.retained = true;
    }

    /**
     * 指定した項目を遅延取得し、未確定の値は次の要求で再試行する。
     * 引き継いだ組の参照は描画イベントごとに一度だけ計測する。
     */
    bool read(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const bool fromReuse, long &fromValue) {
        bool firstBar = fromProperty == CHART_FIRST_VISIBLE_BAR;
        if ((firstBar && this.first >= 0) || (!firstBar && this.visible > 0)) {
            if (this.retained) {
                DrawSyncTiming::recordRangeHit();
                this.retained = false;
            }

            fromValue = this.visible;
            if (firstBar) {
                fromValue = this.first;
            }

            return true;
        }

        if (!DrawSyncTiming::chartInteger(fromChart, fromProperty, 0, fromValue)) {
            return false;
        }

        if (fromValue < 0 || (!firstBar && fromValue == 0)) {
            return true;
        }

        if (fromReuse && this.isEmpty()) {
            this.captured = GetTickCount64();
        }

        if (firstBar) {
            this.first = fromValue;
        } else {
            this.visible = fromValue;
        }

        return true;
    }

private:
    /** 通常版が最後に受け取った現在足時刻。 */
    datetime seriesTime;

    /** 通常版が最後に受け取った履歴本数。 */
    int seriesCount;

    /** 先頭の可視足。未取得時は-1。 */
    long first;

    /** 可視本数。未取得時は0。 */
    long visible;

    /** 組の最初の項目を取得した時刻（ミリ秒）。 */
    ulong captured;

    /** 前回から引き継いだ範囲をまだ参照していない場合true。 */
    bool retained;
};

#endif // MSTNG_DRAW_VISIBLE_RANGE_CACHE_MQH
