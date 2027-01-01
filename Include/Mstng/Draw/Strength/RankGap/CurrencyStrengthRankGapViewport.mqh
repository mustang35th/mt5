//+------------------------------------------------------------------+
//|                              CurrencyStrengthRankGapViewport.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_GAP_VIEWPORT_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_GAP_VIEWPORT_MQH

/**
 * 同一描画内の塗りと文字が共用するチャート表示範囲。
 */
class CurrencyStrengthRankGapViewport {
public:
    /** 幅。 */
    int width;

    /** 高さ。 */
    int height;

    /** サブ画面の上端。 */
    int offset;

    /** 左端の足番号。 */
    int firstVisible;

    /** 表示本数。 */
    int visibleBars;

    /** 拡大率。 */
    int scale;

    /** 表示下限。 */
    double minimum;

    /** 表示上限。 */
    double maximum;

    /** シフト幅。 */
    double shiftSize;

    /** シフトの有無。 */
    bool shifted;

    /**
     * 有効な範囲だけを同じチャートとサブ画面で再利用する。
     */
    bool load(const long fromChartId, const int fromSubWindow) {
        if (this.valid && this.chartId == fromChartId && this.window == fromSubWindow) {
            return true;
        }

        this.chartId = fromChartId;
        this.window = fromSubWindow;
        this.width = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS);
        this.height = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, fromSubWindow);
        this.offset = (int)ChartGetInteger(this.chartId, CHART_WINDOW_YDISTANCE, fromSubWindow);
        this.firstVisible = (int)ChartGetInteger(this.chartId, CHART_FIRST_VISIBLE_BAR);
        this.visibleBars = (int)ChartGetInteger(this.chartId, CHART_VISIBLE_BARS);
        this.scale = (int)ChartGetInteger(this.chartId, CHART_SCALE);
        this.minimum = ChartGetDouble(this.chartId, CHART_PRICE_MIN, fromSubWindow);
        this.maximum = ChartGetDouble(this.chartId, CHART_PRICE_MAX, fromSubWindow);
        this.shiftSize = ChartGetDouble(this.chartId, CHART_SHIFT_SIZE);
        this.shifted = (bool)ChartGetInteger(this.chartId, CHART_SHIFT);
        this.valid = width > 0 && height > 0 && offset >= 0 && firstVisible >= 0 && visibleBars > 0
            && MathIsValidNumber(minimum) && MathIsValidNumber(maximum) && maximum > minimum;

        return this.valid;
    }

    /**
     * 右端の隣接足を含めた最新側の添字を返す。
     */
    int newestIndex() const {
        return MathMax(0, this.firstVisible - this.visibleBars - 1);
    }

    /**
     * 利用可能な本数内で左端の隣接足を含めた最古側の添字を返す。
     */
    int oldestIndex(const int fromCount) const {
        return MathMin(fromCount - 1, this.firstVisible + 1);
    }

    /**
     * バッファの有効件数を含めた描画キーを返す。
     */
    string key(const int fromCount) const {
        return StringFormat("%d:%d:%d:%d:%d:%d:%d:%d:%.12f:%.12f:%.8f:%d",
            this.window, width, height, offset, firstVisible, visibleBars, scale, fromCount,
            minimum, maximum, shiftSize, (int)shifted);
    }

    /**
     * 次の描画に表示範囲を持ち越さない。
     */
    void reset() {
        this.valid = false;
    }

private:
    /** 取得済みのチャートID。 */
    long chartId;

    /** 取得済みのサブ画面番号。 */
    int window;

    /** 表示範囲の取得に成功した場合true。 */
    bool valid;
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_GAP_VIEWPORT_MQH
