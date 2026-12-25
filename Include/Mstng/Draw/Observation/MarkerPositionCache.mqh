//+------------------------------------------------------------------+
//|                                          MarkerPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
#define MSTNG_DRAW_MARKER_POSITION_CACHE_MQH

#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\MarkerProjection.mqh>
#include <Mstng\Draw\Observation\MarkerScrollCache.mqh>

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
        this.direct = false;
        this.readRevision = 0;
        this.viewKey = "";
        this.scroll.clear();
        ArrayFree(this.points);
    }

    /**
     * 同じ系列・表示条件なら追加した領域だけ初期化し、既存点は取得時に時刻と安値を照合する。
     * 表示条件の取得や領域の確保に失敗しても、呼出元は通常の変換を続けられる。
     */
    void prepare(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused) {
        string key = this.getViewKey(fromChartId, fromWidth, fromHeight);
        this.preparePoints(key, fromCount, fromSeriesReused);
    }

    /**
     * 観測添字が同じなら座標配列を維持する。横移動・新規足では従来の3点照合を行う。
     */
    void prepareMarkers(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused, const bool fromAdvanced = false,
            const bool fromSameRecords = false) {
        string oldKey = this.viewKey;
        string key = this.getViewKey(fromChartId, fromWidth, fromHeight);
        this.direct = fromSeriesReused && !fromAdvanced && fromSameRecords
            && key != "" && key == oldKey && ArraySize(this.points) == fromCount;
        if (this.direct) {
            this.preparePoints(key, fromCount, true);
            if (this.direct) {
                DrawWorkload::recordMarkerCopySkip();
            }

            return;
        }

        this.scroll.capture(this.points, fromSeriesReused && oldKey != "");
        this.preparePoints(key, fromCount, false);
        this.scroll.validate(fromChartId, this.readShape, this.viewKey != "", this.viewKey != oldKey, fromAdvanced);
    }

    /**
     * 観測の添字が変わった場合も、足時刻と安値が一致する座標だけを今回の位置に引き継ぐ。
     */
    bool getMarker(const int fromIndex, const datetime fromTime, const double fromLow, int &fromX, int &fromY) {
        if (this.direct) {
            return this.get(fromIndex, fromTime, fromLow, fromX, fromY);
        }

        if (!this.scroll.find(fromTime, fromLow, fromX, fromY)) {
            return false;
        }

        this.store(fromIndex, fromTime, fromLow, fromX, fromY);

        return true;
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

    /** 最後に読み取った表示条件。前回描いた座標のキーとは区別する。 */
    string readKey;

    /** 読込成功時の描画区間。0は共有無効。 */
    long readRevision;

    /** 表示条件を取得したチャート。 */
    long readChart;

    /** 取得時の幅。 */
    int readWidth;

    /** 取得時の高さ。 */
    int readHeight;

    /** 保存マーカーのスクロール時だけ使用する前回座標。 */
    MarkerScrollCache scroll;

    /** 前回の表示条件。 */
    string viewKey;

    /** 同じ観測添字の座標を退避せず照合する場合true。 */
    bool direct;

    /** 表示条件キーの取得時に参照した先頭表示足番号。 */
    long firstVisibleBar;

    /** 表示条件の取得に成功したときの価格下限。 */
    double priceMinimum;

    /** 表示条件の取得に成功したときの価格上限。 */
    double priceMaximum;

    /** 観測添字に対応する変換結果。 */
    MarkerProjection points[];

    /**
     * 取得済みの表示条件で座標領域を準備する。
     */
    void preparePoints(const string fromKey, const int fromCount, const bool fromSeriesReused) {
        int previousSize = ArraySize(this.points);
        if (fromKey == "" || fromCount <= 0 || ArrayResize(this.points, fromCount) != fromCount) {
            this.clear();

            return;
        }

        int first = 0;
        if (fromSeriesReused && this.viewKey == fromKey) {
            first = previousSize;
        }

        for (int i = first; i < fromCount; i++) {
            this.points[i].barTime = 0;
        }

        this.viewKey = fromKey;
    }

    /**
     * 横方向の表示範囲・縮尺・右余白と縦方向の価格範囲を描画ごとに一度確認する。
     */
    string getViewKey(const long fromChartId, const int fromWidth, const int fromHeight) {
        long revision = DrawChartViewCache::getProjectionRevision(fromChartId);
        if (revision > 0 && this.readRevision == revision && this.readChart == fromChartId
                && this.readWidth == fromWidth && this.readHeight == fromHeight) {
            DrawWorkload::recordMarkerViewReuse();

            return this.readKey;
        }

        this.readRevision = 0;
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

        this.readKey = this.readShape + StringFormat("/%I64d", first);
        this.readChart = fromChartId;
        this.readWidth = fromWidth;
        this.readHeight = fromHeight;
        this.readRevision = revision;

        return this.readKey;
    }
};

#endif // MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
