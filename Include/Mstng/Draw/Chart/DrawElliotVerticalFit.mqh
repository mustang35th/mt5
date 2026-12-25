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
#include <Mstng\Draw\Chart\ElliotFitRangeCalculator.mqh>
#include <Mstng\Draw\Chart\ElliotFitRateCache.mqh>
#include <Mstng\Draw\Chart\ElliotFitScaleController.mqh>
#include <Mstng\Draw\Chart\ElliotFitViewState.mqh>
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

        bool movedOnly = false;
        if (!this.calculateFixedRange(
                fromElliotAll,
                movedOnly,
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
        this.viewState.saveChartView(fromElliotAll.marketContext.symbolName, firstVisibleBar, visibleBars,
            chartHeight, fixedMin, fixedMax);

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
        bool viewChanged = this.viewState.isChartViewChanged(firstVisibleBar, visibleBars, chartHeight);
        if (!fromForce && !viewChanged) {
            return false;
        }

        // 計算後は反映成功まで高さを無効にするため、差分適用の可否を先に確定する。
        bool allowDiff = this.viewState.hasAppliedView();
        double fixedMin = 0;
        double fixedMax = 0;

        bool movedOnly = false;
        if (!this.calculateFixedRange(
                fromElliotAll,
                movedOnly,
                fixedMin,
                fixedMax,
                firstVisibleBar,
                visibleBars,
                chartHeight,
                true,
                !viewChanged
        )) {
            return movedOnly;
        }

        if (!this.scale.applyFixedRange(this.logger, fixedMin, fixedMax, allowDiff)) {
            return false;
        }

        this.viewState.saveChartView(fromElliotAll.marketContext.symbolName, firstVisibleBar, visibleBars,
            chartHeight, fixedMin, fixedMax);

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

    /** ラベル位置補正を使用する場合true。 */
    bool useLabelClamp;

    /** 波動ラベルを表示する設定上の上位時間足数。 */
    int higherTimeFrameDisplayCount;

    /** 上下FITが有効な場合true。 */
    bool isEnabledValue;

    /** 固定モードの保存・適用・復元を担当する。 */
    ElliotFitScaleController scale;

    /** 表示位置と価格軸の再利用状態。 */
    ElliotFitViewState viewState;

    /**
     * 表示対象から固定価格範囲を算出する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param toFixedMin 固定下限価格
     * @param toFixedMax 固定上限価格
     * @param toFirstVisibleBar 左端表示バー。取得済みの場合は入力値を再利用する
     * @param toVisibleBars 表示バー数。取得済みの場合は入力値を再利用する
     * @param toChartHeight チャート高さ。取得済みの場合は入力値を再利用する
     * @param toMovedOnly 価格軸の適用を省き、横移動の再描画だけが必要な場合true
     * @param fromChartViewReady 同じ更新内の変更判定で画面3項目を取得済みの場合true
     * @param fromCanReuse 表示条件に変更がなく、前回の固定範囲を維持できる場合true
     * @return 新たに適用する範囲を算出できた場合true
     */
    bool calculateFixedRange(
            ElliotAll *fromElliotAll,
            bool &toMovedOnly,
            double &toFixedMin,
            double &toFixedMax,
            int &toFirstVisibleBar,
            int &toVisibleBars,
            int &toChartHeight,
            bool fromChartViewReady = false,
            bool fromCanReuse = false
    ) {
        if (!fromChartViewReady) {
            this.viewState.readGeometry(toFirstVisibleBar, toVisibleBars, toChartHeight);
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

        if (fromCanReuse && this.viewState.canReuseFixedRange(priceMin, priceMax, layoutHigherTimeFrameDisplayCount,
                this.scale)) {
            return false;
        }

        if (fromChartViewReady && !fromCanReuse && this.viewState.reuseHorizontalView(toFirstVisibleBar,
                toVisibleBars, toChartHeight, priceMin, priceMax, layoutHigherTimeFrameDisplayCount, this.scale)) {
            toMovedOnly = true;

            return false;
        }

        if (!this.rangeCalculator.addPadding(priceMin, priceMax, layoutHigherTimeFrameDisplayCount,
                toChartHeight, toFixedMin, toFixedMax)) {
            return false;
        }

        this.viewState.beginApply(priceMin, priceMax, layoutHigherTimeFrameDisplayCount);

        return true;
    }

    /**
     * 価格履歴と適用済みの表示状態を同時に破棄する。
     */
    void clearChartView() {
        this.invalidateRates();
        this.viewState.clearChartView();
    }
};

#endif
