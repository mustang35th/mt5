//+------------------------------------------------------------------+
//|                                         ElliotChartViewState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CHART_VIEW_STATE_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CHART_VIEW_STATE_MQH

#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>

/**
 * 波動とEMAのラベルを横方向に配置したときのチャート条件。
 * 取得に失敗した場合は前回の正常値を更新せず、次回の取得で再判定する。
 */
struct ElliotChartViewState {
    /** 必要なチャート情報を取得できた場合true。 */
    bool valid;

    /** チャートの横幅。 */
    long width;

    /** 左端の足の位置。 */
    long firstVisibleBar;

    /** 表示本数。 */
    long visibleBars;

    /** 拡大率。 */
    long scale;

    /** 右余白の有効状態。 */
    long chartShift;

    /** 有効時の右余白の大きさ。 */
    double shiftSize;

    /** 固定縮尺1対1の有効状態。 */
    long scaleFix11;

    /** 足当たりの価格幅固定の有効状態。 */
    long scalePointsPerBar;

    /** 特殊縮尺時のチャート高さ。 */
    long height;

    /** 特殊縮尺時の下限価格。 */
    double minimumPrice;

    /** 特殊縮尺時の上限価格。 */
    double maximumPrice;

    /** 最新足の開始時刻。 */
    datetime latestBarTime;

    /**
     * 右余白は有効時だけ、高さと価格範囲は特殊縮尺時だけ取得する。
     */
    bool capture(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.valid = false;
        this.shiftSize = 0.0;
        this.height = 0;
        this.minimumPrice = 0.0;
        this.maximumPrice = 0.0;

        if (!DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0, this.width)
                || !DrawChartViewCache::getInteger(0, CHART_FIRST_VISIBLE_BAR, 0, this.firstVisibleBar)
                || !DrawChartViewCache::getInteger(0, CHART_VISIBLE_BARS, 0, this.visibleBars)
                || !DrawChartViewCache::getInteger(0, CHART_SCALE, 0, this.scale)
                || !DrawChartViewCache::getInteger(0, CHART_SHIFT, 0, this.chartShift)
                || !DrawChartViewCache::getInteger(0, CHART_SCALEFIX_11, 0, this.scaleFix11)
                || !DrawChartViewCache::getInteger(0, CHART_SCALE_PT_PER_BAR, 0, this.scalePointsPerBar)
                || this.width <= 0 || this.firstVisibleBar < 0 || this.visibleBars <= 0) {
            return false;
        }

        if (this.chartShift != 0 && !DrawChartViewCache::getDouble(0, CHART_SHIFT_SIZE, 0, this.shiftSize)) {
            return false;
        }

        if ((this.scaleFix11 != 0 || this.scalePointsPerBar != 0)
                && (!DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0, this.height)
                    || !DrawChartViewCache::getDouble(0, CHART_PRICE_MIN, 0, this.minimumPrice)
                    || !DrawChartViewCache::getDouble(0, CHART_PRICE_MAX, 0, this.maximumPrice))) {
            return false;
        }

        this.latestBarTime = DrawChartViewCache::barTime(fromSymbol, fromTimeFrame, 0);
        this.valid = true;

        return true;
    }

    /**
     * 今回の表示条件を取得でき、前回の正常値から変化した場合だけEMAラベルの再配置を許可する。
     * 取得先は今回の一時変数とし、取得失敗時に前回値を上書きしない。
     */
    bool captureChange(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame,
            const ElliotChartViewState &fromPrevious) {
        return this.capture(fromSymbol, fromTimeFrame) && !this.matches(fromPrevious);
    }

    /**
     * 取得済みの表示条件がすべて一致するかを比較する。
     */
    bool matches(const ElliotChartViewState &fromOther) const {
        return this.valid && fromOther.valid
            && this.width == fromOther.width
            && this.firstVisibleBar == fromOther.firstVisibleBar
            && this.visibleBars == fromOther.visibleBars
            && this.scale == fromOther.scale
            && this.chartShift == fromOther.chartShift
            && this.shiftSize == fromOther.shiftSize
            && this.scaleFix11 == fromOther.scaleFix11
            && this.scalePointsPerBar == fromOther.scalePointsPerBar
            && this.height == fromOther.height
            && this.minimumPrice == fromOther.minimumPrice
            && this.maximumPrice == fromOther.maximumPrice
            && this.latestBarTime == fromOther.latestBarTime;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CHART_VIEW_STATE_MQH
