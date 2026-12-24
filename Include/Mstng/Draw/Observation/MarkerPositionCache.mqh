//+------------------------------------------------------------------+
//|                                          MarkerPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
#define MSTNG_DRAW_MARKER_POSITION_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>

/**
 * 変換に成功した基準点。表示範囲判定と上下位置補正を行う前の座標を保持する。
 */
struct MarkerProjection {
    /** チャート足の開始時刻。0は未取得。 */
    datetime barTime;

    /** 座標変換に使用した安値。 */
    double low;

    /** 横座標。 */
    int positionX;

    /** 縦座標。 */
    int positionY;
};

/**
 * 同じ価格系列・表示条件で描画する保存マーカーの座標を観測添字ごとに保持する。
 * 観測の差し替えと未確定足の安値更新は各点の参照時に判定する。
 */
class MarkerPositionCache {
public:
    /**
     * キャッシュを解放し、次の準備まで直接変換に戻す。
     */
    void clear() {
        this.viewKey = "";
        this.markerShape = "";
        this.previousCount = 0;
        ArrayFree(this.previous);
        ArrayFree(this.points);
    }

    /**
     * 同じ系列・表示条件なら追加した領域だけ初期化し、既存点は取得時に時刻と安値を照合する。
     * 表示条件の取得や領域の確保に失敗しても、呼出元は通常の変換を続けられる。
     */
    void prepare(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused) {
        string key = this.getViewKey(fromChartId, fromWidth, fromHeight);
        int previousSize = ArraySize(this.points);
        if (key == "" || fromCount <= 0 || ArrayResize(this.points, fromCount) != fromCount) {
            this.clear();

            return;
        }

        int first = 0;
        if (fromSeriesReused && this.viewKey == key) {
            first = previousSize;
        }

        for (int i = first; i < fromCount; i++) {
            this.points[i].barTime = 0;
        }

        this.viewKey = key;
    }

    /**
     * 同じ系列の前回座標を時刻順に退避する。横移動時は先頭・中央・末尾の3点を照合する。
     */
    void prepareMarkers(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused) {
        this.previousCount = 0;
        this.shiftX = 0;
        string oldKey = this.viewKey;
        int count = ArraySize(this.points);
        if (fromSeriesReused && oldKey != "" && count > 0 && ArrayResize(this.previous, count) == count) {
            for (int i = 0; i < count; i++) {
                if (this.points[i].barTime <= 0) {
                    continue;
                }

                if (this.previousCount > 0 && this.previous[this.previousCount - 1].barTime >= this.points[i].barTime) {
                    this.previousCount = 0;
                    break;
                }

                this.previous[this.previousCount] = this.points[i];
                this.previousCount++;
            }
        }

        this.prepare(fromChartId, fromWidth, fromHeight, fromCount, false);
        if (this.viewKey == "" || this.markerShape != this.readShape) {
            this.previousCount = 0;
        }

        this.markerShape = this.readShape;
        if (this.viewKey == oldKey) {
            return;
        }

        if (this.previousCount < 3 || !this.verifyScroll(fromChartId, 0)
                || !this.verifyScroll(fromChartId, this.previousCount / 2)
                || !this.verifyScroll(fromChartId, this.previousCount - 1)) {
            this.previousCount = 0;
        }
    }

    /**
     * 観測の添字が変わった場合も、足時刻と安値が一致する座標だけを今回の位置に引き継ぐ。
     */
    bool getMarker(const int fromIndex, const datetime fromTime, const double fromLow, int &fromX, int &fromY) {
        int left = 0;
        int right = this.previousCount - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            if (this.previous[middle].barTime < fromTime) {
                left = middle + 1;
            } else if (this.previous[middle].barTime > fromTime) {
                right = middle - 1;
            } else {
                if (this.previous[middle].low != fromLow) {
                    return false;
                }

                fromX = this.previous[middle].positionX + this.shiftX;
                fromY = this.previous[middle].positionY;
                this.store(fromIndex, fromTime, fromLow, fromX, fromY);

                return true;
            }
        }

        return false;
    }

    /**
     * 基準点の照合に使った表示条件を返す。取得失敗時は空文字列。
     */
    string getProjectionKey() const { return this.viewKey; }

    /**
     * 前回の描画以降、拡大率・価格軸・表示位置・画面サイズが同じか確認する。
     */
    bool matchesView(const long fromChartId, const int fromWidth, const int fromHeight) {
        return this.viewKey != "" && this.viewKey == this.getViewKey(fromChartId, fromWidth, fromHeight);
    }

    /**
     * 直近の表示条件キーに含まれる先頭足番号を返す。無効時は-1。
     */
    long getFirstVisibleBar() const {
        if (this.viewKey == "") {
            return -1;
        }

        return this.firstVisibleBar;
    }

    /**
     * 今回の表示条件の照合に使用したメインチャートの価格範囲を返す。
     */
    bool getPriceRange(double &fromMinimum, double &fromMaximum) {
        if (this.viewKey == "") {
            return false;
        }

        fromMinimum = this.priceMinimum;
        fromMaximum = this.priceMaximum;

        return true;
    }

    /**
     * 表示条件の照合後も有効な基準点の時刻を返す。未取得・無効化済みは0。
     */
    datetime getBarTime(const int fromIndex) const {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return 0;
        }

        return this.points[fromIndex].barTime;
    }

    /**
     * 同じ添字・時刻・安値の座標だけを返す。
     */
    bool get(const int fromIndex, const datetime fromTime, const double fromLow,
            int &fromX, int &fromY) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.points) || fromTime <= 0
                || this.points[fromIndex].barTime != fromTime || this.points[fromIndex].low != fromLow) {
            return false;
        }

        fromX = this.points[fromIndex].positionX;
        fromY = this.points[fromIndex].positionY;

        return true;
    }

    /**
     * 画面外も含め、成功した座標変換だけを保存する。
     */
    void store(const int fromIndex, const datetime fromTime, const double fromLow,
            const int fromX, const int fromY) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return;
        }

        this.points[fromIndex].barTime = fromTime;
        this.points[fromIndex].low = fromLow;
        this.points[fromIndex].positionX = fromX;
        this.points[fromIndex].positionY = fromY;
    }

private:
    /** 直近の取得条件から先頭バーだけを除いた比較用キー。 */
    string readShape;

    /** マーカーの描画時に確定した比較用キー。 */
    string markerShape;

    /** 時刻順に詰めた前回のマーカー。波動ラベルのキャッシュでは使わない。 */
    MarkerProjection previous[];

    /** 前回の有効な座標数。 */
    int previousCount;

    /** 3点で確認した横移動量。 */
    int shiftX;

    /** 前回の表示条件。 */
    string viewKey;

    /** 表示条件キーの取得時に参照した先頭表示足番号。 */
    long firstVisibleBar;

    /** 表示条件の取得に成功したときの価格下限。 */
    double priceMinimum;

    /** 表示条件の取得に成功したときの価格上限。 */
    double priceMaximum;

    /** 観測添字に対応する変換結果。 */
    MarkerProjection points[];

    /**
     * 変換失敗・縦座標のずれ・横移動量の不一致があれば全件を実測に戻す。
     */
    bool verifyScroll(const long fromChartId, const int fromIndex) {
        int pointX = 0;
        int pointY = 0;
        MarkerProjection point = this.previous[fromIndex];
        if (!DrawSyncTiming::project(fromChartId, 0, point.barTime, point.low, pointX, pointY)
                || pointY != point.positionY || (fromIndex > 0 && pointX - point.positionX != this.shiftX)) {
            return false;
        }

        this.shiftX = pointX - point.positionX;

        return true;
    }

    /**
     * 横方向の表示範囲・縮尺・右余白と縦方向の価格範囲を描画ごとに一度確認する。
     */
    string getViewKey(const long fromChartId, const int fromWidth, const int fromHeight) {
        long first = 0;
        long visible = 0;
        long scale = 0;
        long shift = 0;
        long scaleFix = 0;
        long scalePoints = 0;
        double shiftSize = 0.0;
        double minimum = 0.0;
        double maximum = 0.0;
        if (!DrawChartViewCache::getInteger(fromChartId, CHART_FIRST_VISIBLE_BAR, 0, first)
                || !DrawChartViewCache::getInteger(fromChartId, CHART_VISIBLE_BARS, 0, visible)
                || !DrawChartViewCache::getInteger(fromChartId, CHART_SCALE, 0, scale)
                || !DrawChartViewCache::getInteger(fromChartId, CHART_SHIFT, 0, shift)
                || !DrawChartViewCache::getInteger(fromChartId, CHART_SCALEFIX_11, 0, scaleFix)
                || !DrawChartViewCache::getInteger(fromChartId, CHART_SCALE_PT_PER_BAR, 0, scalePoints)
                || (shift != 0 && !DrawChartViewCache::getDouble(fromChartId, CHART_SHIFT_SIZE, 0, shiftSize))
                || !DrawChartViewCache::getDouble(fromChartId, CHART_PRICE_MIN, 0, minimum)
                || !DrawChartViewCache::getDouble(fromChartId, CHART_PRICE_MAX, 0, maximum)
                || first < 0 || visible <= 0 || maximum <= minimum) {
            return "";
        }

        this.firstVisibleBar = first;
        this.priceMinimum = minimum;
        this.priceMaximum = maximum;

        this.readShape = StringFormat("%I64d/%d/%d/%I64d/%I64d/%I64d/%.17g/%I64d/%I64d/%.17g/%.17g",
            fromChartId, fromWidth, fromHeight, visible, scale, shift, shiftSize,
            scaleFix, scalePoints, minimum, maximum);

        return this.readShape + StringFormat("/%I64d", first);
    }
};

#endif // MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
