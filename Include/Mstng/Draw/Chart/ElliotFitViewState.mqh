//+------------------------------------------------------------------+
//|                                           ElliotFitViewState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_VIEW_STATE_MQH
#define MSTNG_ELLIOT_FIT_VIEW_STATE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\ElliotFitScaleController.mqh>

/**
 * 上下FITの表示範囲と適用済みの価格軸を保持する。
 * 再計算から反映成功までの間は差分適用を許可しない。
 */
class ElliotFitViewState {
public:
    /**
     * 表示範囲の取得を初回計算と変更判定で共用する。
     */
    void readGeometry(int &toFirstVisibleBar, int &toVisibleBars, int &toChartHeight) {
        ulong started = GetMicrosecondCount();
        toFirstVisibleBar = (int)DrawChartViewCache::getInteger(0, CHART_FIRST_VISIBLE_BAR, 0);
        DrawWorkload::recordStatus(fitFirstUs, fitFirstMaxUs, GetMicrosecondCount() - started);

        started = GetMicrosecondCount();
        toVisibleBars = (int)DrawChartViewCache::getInteger(0, CHART_VISIBLE_BARS, 0);
        DrawWorkload::recordStatus(fitVisibleUs, fitVisibleMaxUs, GetMicrosecondCount() - started);

        started = GetMicrosecondCount();
        toChartHeight = (int)DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
        DrawWorkload::recordStatus(fitHeightUs, fitHeightMaxUs, GetMicrosecondCount() - started);
    }

    /**
     * 前回の適用が完了しているか返す。
     */
    bool hasAppliedView() const {
        return this.lastChartHeight > 0;
    }

    /**
     * 余白計算の入力を記録し、反映成功まで高さを無効にする。
     */
    void beginApply(const double fromMin, const double fromMax, const int fromLayoutCount) {
        this.lastChartHeight = -1;
        this.lastRangeMin = fromMin;
        this.lastRangeMax = fromMax;
        this.lastLayoutCount = fromLayoutCount;
    }

    /**
     * 表示位置・高さ・価格軸が変わらない場合だけ、余白計算の入力と固定モードを照合する。
     */
    bool canReuseFixedRange(const double fromMin, const double fromMax, const int fromLayoutCount,
            ElliotFitScaleController &fromScale) {
        if (this.lastRangeMin != fromMin || this.lastRangeMax != fromMax || this.lastLayoutCount != fromLayoutCount
                || this.lastPriceMax <= this.lastPriceMin) {
            return false;
        }

        return fromScale.isFixedMode();
    }

    /**
     * 横移動だけなら適用済み価格軸を確認し、位置だけを記録する。
     */
    bool reuseHorizontalView(const int fromFirst, const int fromVisible, const int fromHeight,
            const double fromMin, const double fromMax, const int fromLayoutCount,
            ElliotFitScaleController &fromScale) {
        if (this.lastChartHeight != fromHeight
                || (this.lastFirstVisibleBar == fromFirst && this.lastVisibleBars == fromVisible)
                || !this.canReuseFixedRange(fromMin, fromMax, fromLayoutCount, fromScale)
                || this.readPrice(CHART_PRICE_MIN, fitPriceMinUs, fitPriceMinMaxUs) != this.lastPriceMin
                || this.readPrice(CHART_PRICE_MAX, fitPriceMaxUs, fitPriceMaxMaxUs) != this.lastPriceMax) {
            return false;
        }

        this.lastFirstVisibleBar = fromFirst;
        this.lastVisibleBars = fromVisible;

        return true;
    }

    /**
     * 前回更新後に表示範囲が変化したか判定する。
     *
     * @param toFirstVisibleBar 同じ更新内の再計算にも使用する左端表示バー
     * @param toVisibleBars 同じ更新内の再計算にも使用する表示バー数
     * @param toChartHeight 同じ更新内の再計算にも使用するチャート高さ
     * @param fromReusePrice 表示世代と分析足が一致し、照合済みの形状・上下限を再利用できる場合true。
     * @return 変化した場合true
     */
    bool isChartViewChanged(int &toFirstVisibleBar, int &toVisibleBars, int &toChartHeight,
            ElliotFitScaleController &fromScale, const bool fromReusePrice = false) {
        // 同じ足・表示世代・照合期限内なら、再分析でも前回の実測範囲で極値を再計算できる。
        if (fromReusePrice && this.hasAppliedView() && this.lastFirstVisibleBar >= 0 && this.lastVisibleBars > 0) {
            toFirstVisibleBar = this.lastFirstVisibleBar;
            toVisibleBars = this.lastVisibleBars;
            toChartHeight = this.lastChartHeight;
            DrawWorkload::recordCheck(fitPriceSkip);

            return false;
        }

        this.readGeometry(toFirstVisibleBar, toVisibleBars, toChartHeight);
        if (toFirstVisibleBar != this.lastFirstVisibleBar
                || toVisibleBars != this.lastVisibleBars
                || toChartHeight != this.lastChartHeight) {
            return true;
        }

        return this.boundsChanged(fromScale);
    }

    /**
     * 反映要求直後の価格軸の同期取得を避け、次回は実測値と要求値を比較する。
     * 手動変更や反映のずれは従来の許容幅で検出する。
     *
     * @param fromSymbol 銘柄名
     * @param fromFirstVisibleBar 左端表示バー
     * @param fromVisibleBars 表示バー数
     * @param fromChartHeight チャート高さ
     */
    void saveChartView(
            const string fromSymbol,
            int fromFirstVisibleBar,
            int fromVisibleBars,
            int fromChartHeight,
            const double fromFixedMin,
            const double fromFixedMax
    ) {
        this.lastFirstVisibleBar = fromFirstVisibleBar;
        this.lastVisibleBars = fromVisibleBars;
        this.lastChartHeight = fromChartHeight;
        this.preferFixedBounds = false;
        this.lastPriceMin = fromFixedMin;
        this.lastPriceMax = fromFixedMax;
        this.lastPoint = SymbolInfoDouble(fromSymbol, SYMBOL_POINT);
    }

    /**
     * 保存しているチャート表示状態をクリアする。
     */
    void clearChartView() {
        this.lastRangeMin = 0;
        this.lastRangeMax = 0;
        this.lastLayoutCount = 0;
        this.lastFirstVisibleBar = -1;
        this.lastVisibleBars = -1;
        this.lastChartHeight = -1;
        this.preferFixedBounds = false;
        this.lastPriceMin = 0;
        this.lastPriceMax = 0;
        this.lastPoint = 0;
    }

private:
    /**
     * 前回固定値だけが一致した場合は固定値を先に確認し、表示価格との二重照合を避ける。
     */
    bool boundsChanged(ElliotFitScaleController &fromScale) {
        bool checkedFixed = this.preferFixedBounds;
        if (checkedFixed && this.matchesFixedBounds(fromScale)) {
            return false;
        }

        bool differs = this.displayBoundsDiffer();
        this.preferFixedBounds = differs && !checkedFixed && this.matchesFixedBounds(fromScale);

        return differs && !this.preferFixedBounds;
    }

    /**
     * 表示中の上下限が前回設定値から許容幅を超えて変化したか確認する。
     */
    bool displayBoundsDiffer() {
        double priceMin = this.readPrice(CHART_PRICE_MIN, fitPriceMinUs, fitPriceMinMaxUs);
        double priceMax = this.readPrice(CHART_PRICE_MAX, fitPriceMaxUs, fitPriceMaxMaxUs);
        double tolerance = this.lastPoint;
        if (tolerance <= 0) {
            tolerance = 0.00000001;
        }

        return MathAbs(priceMin - this.lastPriceMin) > tolerance
            || MathAbs(priceMax - this.lastPriceMax) > tolerance;
    }

    /**
     * 固定モードと設定済みの上下限の両方を照合する。
     */
    bool matchesFixedBounds(ElliotFitScaleController &fromScale) {
        return this.hasAppliedView() && fromScale.isFixedMode()
            && this.readPrice(CHART_FIXED_MIN, fitFixedMinUs, fitFixedMinMaxUs) == this.lastPriceMin
            && this.readPrice(CHART_FIXED_MAX, fitFixedMaxUs, fitFixedMaxMaxUs) == this.lastPriceMax;
    }

    /**
     * 価格軸の各同期取得を別々に計測する。
     */
    double readPrice(const ENUM_CHART_PROPERTY_DOUBLE fromProperty, const ENUM_DRAW_CHECK_DETAIL fromTotal,
            const ENUM_DRAW_CHECK_DETAIL fromPeak) {
        ulong started = GetMicrosecondCount();
        double value = DrawChartViewCache::getDouble(0, fromProperty, 0);
        DrawWorkload::recordStatus(fromTotal, fromPeak, GetMicrosecondCount() - started);

        return value;
    }

    /** 前回更新時の左端表示バー。 */
    int lastFirstVisibleBar;

    /** 前回更新時の表示バー数。 */
    int lastVisibleBars;

    /** 前回更新時のチャート高さ。 */
    int lastChartHeight;

    /** 前回更新時の表示下限価格。 */
    double lastPriceMin;

    /** 前回更新時の表示上限価格。 */
    double lastPriceMax;

    /** 価格変更比較用の最小価格単位。 */
    double lastPoint;

    /** 価格軸の反映が遅れている間は、固定値の照合を優先する。 */
    bool preferFixedBounds;

    /** 上下余白を加える前の表示対象の最安値。 */
    double lastRangeMin;

    /** 上下余白を加える前の表示対象の最高値。 */
    double lastRangeMax;

    /** 上下余白の計算に使用した上位時間足数。 */
    int lastLayoutCount;
};

#endif // MSTNG_ELLIOT_FIT_VIEW_STATE_MQH
