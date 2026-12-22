//+------------------------------------------------------------------+
//|                                        DrawElliotVerticalFit.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef __DRAW_ELLIOT_VERTICAL_FIT_MQH__
#define __DRAW_ELLIOT_VERTICAL_FIT_MQH__

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\ElliotFitRangeCalculator.mqh>
#include <Mstng\Draw\Chart\ElliotFitRateCache.mqh>
#include <Mstng\Draw\Chart\ElliotFitScaleController.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 画面内のElliott波動ラベルが上下へ収まるよう価格軸を調整するクラス。
 *
 * 現在表示中のローソク足と、DrawElliotが描画する現在足および設定上位足の
 * ZigZagポイントから価格範囲を算出し、ラベル用の上下余白を加えて固定する。
 * FIT解除時は、変更前の価格軸設定を復元する。
 * Visual Testerでは価格軸固定を使用せず、DrawElliot側のラベル位置補正を有効化する。
 */
class DrawElliotVerticalFit {
public:
    /**
     * 価格軸設定と表示範囲の初期値を設定する。
     *
     * @param fromUseLabelClamp ラベル位置補正を使用する場合true
     * @param fromHigherTimeFrameDisplayCount 波動ラベルを表示する上位時間足数
     */
    DrawElliotVerticalFit(
        bool fromUseLabelClamp = false,
        int fromHigherTimeFrameDisplayCount = 2
    ) : scale(0) {
        this.logger.setLevel(LOG_INFO);
        this.chartId = 0;
        this.useLabelClamp = fromUseLabelClamp;
        this.higherTimeFrameDisplayCount = fromHigherTimeFrameDisplayCount;

        if (this.higherTimeFrameDisplayCount != 2
                && this.higherTimeFrameDisplayCount != 3) {
            this.higherTimeFrameDisplayCount = 2;
        }

        this.isEnabledValue = false;
        this.clearChartView();
    }

    /**
     * デストラクタ。
     */
    ~DrawElliotVerticalFit() {
    }

    /**
     * 上下FITを有効化する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return FITを適用できた場合true
     */
    bool enable(ElliotAll *fromElliotAll) {
        DrawSyncScope syncScope(syncFit);
        if (fromElliotAll == NULL) {
            return false;
        }

        if (this.isEnabledValue) {
            return this.update(fromElliotAll, true);
        }

        this.logger.setMarketContext(fromElliotAll.marketContext);

        if (this.useLabelClamp) {
            this.isEnabledValue = true;
            this.clearChartView();

            return true;
        }

        double fixedMin = 0;
        double fixedMax = 0;
        int firstVisibleBar = 0;
        int visibleBars = 0;
        int chartHeight = 0;

        if (!this.calculateFixedRange(
                fromElliotAll,
                fixedMin,
                fixedMax,
                firstVisibleBar,
                visibleBars,
                chartHeight
        )) {
            return false;
        }

        if (!this.scale.saveOriginalScale(this.logger)) {
            return false;
        }

        if (!this.scale.applyFixedRange(this.logger, fixedMin, fixedMax)) {
            this.restore();

            return false;
        }

        this.isEnabledValue = true;
        this.saveChartView(fromElliotAll, firstVisibleBar, visibleBars, chartHeight);

        return true;
    }

    /**
     * 表示範囲または分析結果の変更に合わせて上下FITを更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromForce trueの場合、表示範囲が同じでもローソク足と波動の高安値を確認する
     * @return 価格軸を更新した場合true
     */
    bool update(ElliotAll *fromElliotAll, bool fromForce = false) {
        DrawSyncScope syncScope(syncFit);
        if (!this.isEnabledValue || fromElliotAll == NULL) {
            return false;
        }

        if (this.useLabelClamp) {
            return true;
        }

        int firstVisibleBar = 0;
        int visibleBars = 0;
        int chartHeight = 0;
        bool viewChanged = this.isChartViewChanged(firstVisibleBar, visibleBars, chartHeight);
        if (!fromForce && !viewChanged) {
            return false;
        }

        // 計算後は反映成功まで高さを無効にするため、差分適用の可否を先に確定する。
        bool allowDiff = this.lastChartHeight > 0;
        double fixedMin = 0;
        double fixedMax = 0;

        if (!this.calculateFixedRange(
                fromElliotAll,
                fixedMin,
                fixedMax,
                firstVisibleBar,
                visibleBars,
                chartHeight,
                true,
                !viewChanged
        )) {
            return false;
        }

        if (!this.scale.applyFixedRange(this.logger, fixedMin, fixedMax, allowDiff)) {
            return false;
        }

        this.saveChartView(fromElliotAll, firstVisibleBar, visibleBars, chartHeight);

        return true;
    }

    /**
     * 上下FIT適用前の価格軸設定を復元する。
     *
     * @return 復元できた場合true
     */
    bool restore() {
        DrawSyncScope syncScope(syncFit);
        if (!this.useLabelClamp && !this.scale.restore(this.logger)) {
            return false;
        }

        this.isEnabledValue = false;
        this.clearChartView();

        return true;
    }

    /**
     * 上下FITが有効か判定する。
     *
     * @return 有効な場合true
     */
    bool isEnabled() {
        return this.isEnabledValue;
    }

    /**
     * 価格履歴の再計算後は同じ最新足でも確定足の範囲を取得し直す。
     */
    void invalidateRates() {
        this.rateCache.invalidateRates();
    }

private:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /** 確定足の表示範囲。 */
    ElliotFitRateCache rateCache;

    /** 波動ポイントとラベル余白の計算。 */
    ElliotFitRangeCalculator rangeCalculator;

    /** 操作対象チャートID。 */
    long chartId;

    /** ラベル位置補正を使用する場合true。 */
    bool useLabelClamp;

    /** 波動ラベルを表示する設定上の上位時間足数。 */
    int higherTimeFrameDisplayCount;

    /** 上下FITが有効な場合true。 */
    bool isEnabledValue;

    /** 固定モードの保存・適用・復元を担当する。 */
    ElliotFitScaleController scale;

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

    /** 上下余白を加える前の表示対象の最安値。 */
    double lastRangeMin;

    /** 上下余白を加える前の表示対象の最高値。 */
    double lastRangeMax;

    /** 上下余白の計算に使用した上位時間足数。 */
    int lastLayoutCount;

    /**
     * 表示対象から固定価格範囲を算出する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param toFixedMin 固定下限価格
     * @param toFixedMax 固定上限価格
     * @param toFirstVisibleBar 左端表示バー。取得済みの場合は入力値を再利用する
     * @param toVisibleBars 表示バー数。取得済みの場合は入力値を再利用する
     * @param toChartHeight チャート高さ。取得済みの場合は入力値を再利用する
     * @param fromChartViewReady 同じ更新内の変更判定で画面3項目を取得済みの場合true
     * @param fromCanReuse 表示条件に変更がなく、前回の固定範囲を維持できる場合true
     * @return 新たに適用する範囲を算出できた場合true
     */
    bool calculateFixedRange(
            ElliotAll *fromElliotAll,
            double &toFixedMin,
            double &toFixedMax,
            int &toFirstVisibleBar,
            int &toVisibleBars,
            int &toChartHeight,
            bool fromChartViewReady = false,
            bool fromCanReuse = false
    ) {
        if (!fromChartViewReady) {
            toFirstVisibleBar = (int)DrawChartViewCache::getInteger(this.chartId, CHART_FIRST_VISIBLE_BAR, 0);
            toVisibleBars = (int)DrawChartViewCache::getInteger(this.chartId, CHART_VISIBLE_BARS, 0);
            toChartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        }

        if (toFirstVisibleBar < 0 || toVisibleBars <= 0 || toChartHeight <= 0) {
            return false;
        }

        int rightVisibleBar = toFirstVisibleBar - toVisibleBars + 1;

        if (rightVisibleBar < 0) {
            rightVisibleBar = 0;
        }

        double priceMin = 0;
        double priceMax = 0;

        if (!this.rateCache.getVisibleRateRange(
                this.logger,
                fromElliotAll.marketContext,
                rightVisibleBar,
                toFirstVisibleBar,
                priceMin,
                priceMax
        )) {
            return false;
        }

        int layoutHigherTimeFrameDisplayCount =
            this.rangeCalculator.getLayoutHigherTimeFrameDisplayCount(fromElliotAll, this.higherTimeFrameDisplayCount);

        this.rangeCalculator.addVisibleElliotRange(
            fromElliotAll,
            rightVisibleBar,
            toFirstVisibleBar,
            priceMin,
            priceMax,
            layoutHigherTimeFrameDisplayCount,
            this.rateCache.getLeftTime()
        );

        if (fromCanReuse && this.canReuseFixedRange(priceMin, priceMax, layoutHigherTimeFrameDisplayCount)) {
            return false;
        }

        if (!this.rangeCalculator.addPadding(priceMin, priceMax, layoutHigherTimeFrameDisplayCount,
                toChartHeight, toFixedMin, toFixedMax)) {
            return false;
        }

        // 適用に失敗した場合は、saveChartViewで高さが確定するまで再利用しない。
        this.lastChartHeight = -1;
        this.lastRangeMin = priceMin;
        this.lastRangeMax = priceMax;
        this.lastLayoutCount = layoutHigherTimeFrameDisplayCount;

        return true;
    }

    /**
     * 表示位置・高さ・価格軸が変わらない場合だけ、余白計算の入力と固定モードを照合する。
     */
    bool canReuseFixedRange(const double fromMin, const double fromMax, const int fromLayoutCount) {
        if (this.lastRangeMin != fromMin || this.lastRangeMax != fromMax || this.lastLayoutCount != fromLayoutCount
                || this.lastPriceMax <= this.lastPriceMin) {
            return false;
        }

        return this.scale.isFixedMode();
    }

    /**
     * 前回更新後に表示範囲が変化したか判定する。
     *
     * @param toFirstVisibleBar 同じ更新内の再計算にも使用する左端表示バー
     * @param toVisibleBars 同じ更新内の再計算にも使用する表示バー数
     * @param toChartHeight 同じ更新内の再計算にも使用するチャート高さ
     * @return 変化した場合true
     */
    bool isChartViewChanged(int &toFirstVisibleBar, int &toVisibleBars, int &toChartHeight) {
        toFirstVisibleBar = (int)DrawChartViewCache::getInteger(this.chartId, CHART_FIRST_VISIBLE_BAR, 0);
        toVisibleBars = (int)DrawChartViewCache::getInteger(this.chartId, CHART_VISIBLE_BARS, 0);
        toChartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);

        if (toFirstVisibleBar != this.lastFirstVisibleBar
                || toVisibleBars != this.lastVisibleBars
                || toChartHeight != this.lastChartHeight) {
            return true;
        }

        double priceMin = DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MIN, 0);
        double priceMax = DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MAX, 0);
        double tolerance = this.lastPoint;

        if (tolerance <= 0) {
            tolerance = 0.00000001;
        }

        if (MathAbs(priceMin - this.lastPriceMin) > tolerance
                || MathAbs(priceMax - this.lastPriceMax) > tolerance) {
            return true;
        }

        return false;
    }

    /**
     * 更新後のチャート表示状態を保存する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromFirstVisibleBar 左端表示バー
     * @param fromVisibleBars 表示バー数
     * @param fromChartHeight チャート高さ
     */
    void saveChartView(
            ElliotAll *fromElliotAll,
            int fromFirstVisibleBar,
            int fromVisibleBars,
            int fromChartHeight
    ) {
        this.lastFirstVisibleBar = fromFirstVisibleBar;
        this.lastVisibleBars = fromVisibleBars;
        this.lastChartHeight = fromChartHeight;
        this.lastPriceMin = DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MIN, 0);
        this.lastPriceMax = DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MAX, 0);
        this.lastPoint = SymbolInfoDouble(fromElliotAll.marketContext.symbolName, SYMBOL_POINT);
    }

    /**
     * 保存しているチャート表示状態をクリアする。
     */
    void clearChartView() {
        this.invalidateRates();
        this.lastRangeMin = 0;
        this.lastRangeMax = 0;
        this.lastLayoutCount = 0;
        this.lastFirstVisibleBar = -1;
        this.lastVisibleBars = -1;
        this.lastChartHeight = -1;
        this.lastPriceMin = 0;
        this.lastPriceMax = 0;
        this.lastPoint = 0;
    }
};

#endif
