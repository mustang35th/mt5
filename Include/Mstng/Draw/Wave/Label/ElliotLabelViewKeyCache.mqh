//+------------------------------------------------------------------+
//|                                      ElliotLabelViewKeyCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_LABEL_VIEW_KEY_CACHE_MQH
#define MSTNG_ELLIOT_LABEL_VIEW_KEY_CACHE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>

/**
 * 描画区間内で読み取ったチャートの表示範囲を保持する。
 * 照合に使う前回描画済みのキーは座標キャッシュ側で管理する。
 */
class ElliotLabelViewKeyCache {
public:
    /**
     * 同じ描画区間でも次回の読込をやり直す。
     */
    void invalidateView() {
        this.readRevision = 0;
    }

    /**
     * 横移動の照合に使う先頭足を除いた条件を返す。
     */
    string getShape() const { return this.readShape; }

    /**
     * 時刻から横座標への変換条件を返す。
     */
    string horizontalKey() const { return this.readHorizontal; }

    /**
     * 直近の取得に成功した先頭足を返す。
     */
    long firstBar() const { return this.firstVisibleBar; }

    /**
     * 直近の価格下限を返す。
     */
    double minimumPrice() const { return this.priceMinimum; }

    /**
     * 直近の価格上限を返す。
     */
    double maximumPrice() const { return this.priceMaximum; }

    /**
     * 横方向の表示範囲・縮尺・右余白と縦方向の価格範囲を描画ごとに一度確認する。
     */
    string getViewKey(const long fromChartId, const int fromWidth, const int fromHeight) {
        long revision = DrawChartViewCache::getProjectionRevision(fromChartId);
        if (revision > 0 && this.readRevision == revision && this.readChart == fromChartId
                && this.readWidth == fromWidth && this.readHeight == fromHeight) {
            DrawWorkload::recordLabelViewReuse();

            return this.readKey;
        }

        this.invalidRangeKey = "";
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
        if (DrawWorkload::isActive()) {
            ResetLastError();
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_FIRST_VISIBLE_BAR, 0, first)) {
            DrawWorkload::recordViewError(viewApiFirstBar, GetLastError());

            return "";
        }

        if (first < 0) {
            DrawWorkload::recordCheck(viewInvalidFirst);

            return "";
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_VISIBLE_BARS, 0, visible)) {
            DrawWorkload::recordViewError(viewApiVisibleBars, GetLastError());

            return "";
        }

        if (visible <= 0) {
            DrawWorkload::recordCheck(viewInvalidVisible);

            return "";
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_SCALE, 0, scale)) {
            DrawWorkload::recordViewError(viewApiScale, GetLastError());

            return "";
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_SHIFT, 0, shift)) {
            DrawWorkload::recordViewError(viewApiShift, GetLastError());

            return "";
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_SCALEFIX_11, 0, scaleFix)) {
            DrawWorkload::recordViewError(viewApiScaleFix11, GetLastError());

            return "";
        }

        if (!DrawChartViewCache::getInteger(fromChartId, CHART_SCALE_PT_PER_BAR, 0, scalePoints)) {
            DrawWorkload::recordViewError(viewApiScalePoints, GetLastError());

            return "";
        }

        if (shift != 0 && !DrawChartViewCache::getDouble(fromChartId, CHART_SHIFT_SIZE, 0, shiftSize)) {
            DrawWorkload::recordViewError(viewApiShiftSize, GetLastError());

            return "";
        }

        if (!this.readPrices(fromChartId, minimum, maximum)) {
            if (this.invalidRange) {
                DrawWorkload::recordInvalidRange(fromChartId, fromWidth, fromHeight, first, visible, scale, minimum, maximum);
                this.invalidRangeKey = StringFormat("%I64d/%d/%d/%I64d/%I64d/%I64d/%I64d/%.17g/%I64d/%I64d/%.17g/%.17g",
                    fromChartId, fromWidth, fromHeight, first, visible, scale, shift, shiftSize, scaleFix, scalePoints, minimum, maximum);
            }

            return "";
        }

        this.firstVisibleBar = first;
        this.priceMinimum = minimum;
        this.priceMaximum = maximum;

        string geometry = StringFormat("%I64d/%d/%d/%I64d/%I64d/%I64d/%.17g/%I64d/%I64d",
            fromChartId, fromWidth, fromHeight, visible, scale, shift, shiftSize,
            scaleFix, scalePoints);
        string firstKey = StringFormat("/%I64d", first);
        this.readHorizontal = geometry + firstKey;
        this.readShape = geometry + StringFormat("/%.17g/%.17g", minimum, maximum);
        this.readKey = this.readShape + firstKey;
        this.readChart = fromChartId;
        this.readWidth = fromWidth;
        this.readHeight = fromHeight;
        this.readRevision = revision;

        return this.readKey;
    }

    /**
     * API失敗と正常な価格範囲は待機対象に含めない。
     */
    string getInvalidRangeKey() const { return this.invalidRangeKey; }

private:
    /** 直近の価格取得で上下限の値だけが不正だったか。 */
    bool invalidRange;

    /** ラベルの再試行を制限できる表示条件。 */
    string invalidRangeKey;

    /**
     * 上下限のどちらかが取得不能なら直変換へ戻す。
     * 両方の取得に成功して値の組が無効な場合だけ、共有値を破棄して再試行する。
     */
    bool readPrices(const long fromChartId, double &fromMinimum, double &fromMaximum) {
        for (int i = 0; i < 2; i++) {
            this.invalidRange = false;
            if (!DrawChartViewCache::getDouble(fromChartId, CHART_PRICE_MIN, 0, fromMinimum)) {
                DrawWorkload::recordViewError(viewApiPriceMin, GetLastError());

                return false;
            }

            if (!DrawChartViewCache::getDouble(fromChartId, CHART_PRICE_MAX, 0, fromMaximum)) {
                DrawWorkload::recordViewError(viewApiPriceMax, GetLastError());

                return false;
            }

            if (MathIsValidNumber(fromMinimum) && MathIsValidNumber(fromMaximum) && fromMaximum > fromMinimum) {
                if (i > 0) {
                    DrawWorkload::recordCheck(viewRangeRecovered);
                }

                return true;
            }

            this.invalidRange = true;
            if (i == 0) {
                DrawWorkload::recordCheck(viewInvalidRange);
                if (!DrawChartViewCache::beginPriceRetry(fromChartId)) {
                    return false;
                }

                DrawWorkload::recordCheck(viewRangeRetry);
            }
        }

        return false;
    }

    /** 直近の取得条件から先頭バーだけを除いた比較用キー。 */
    string readShape;

    /** 価格範囲を除いた画面と先頭足の識別子 */
    string readHorizontal;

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

    /** 表示条件キーの取得時に参照した先頭表示足番号。 */
    long firstVisibleBar;

    /** 表示条件の取得に成功したときの価格下限。 */
    double priceMinimum;

    /** 表示条件の取得に成功したときの価格上限。 */
    double priceMaximum;
};

#endif // MSTNG_ELLIOT_LABEL_VIEW_KEY_CACHE_MQH
