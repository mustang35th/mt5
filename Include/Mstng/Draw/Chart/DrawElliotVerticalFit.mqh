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
#include <Mstng\Draw\Chart\ElliotFitCalculationResult.mqh>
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

        ElliotFitCalculationResult result = {};
        this.calculateFixedRange(fromElliotAll, result);
        if (result.status != elliotFitApply) {
            return false;
        }

        if (!this.scale.saveOriginalScale(this.logger)) {
            return false;
        }

        if (!this.scale.applyFixedRange(this.logger, result.fixedMin, result.fixedMax)) {
            this.restore();

            return false;
        }

        this.isEnabledValue = true;
        this.viewState.saveChartView(fromElliotAll.marketContext.symbolName, result.firstVisibleBar, result.visibleBars,
            result.chartHeight, result.fixedMin, result.fixedMax);

        return true;
    }

    /**
     * 表示範囲または分析結果の変更に合わせて上下FITを更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromForce trueの場合、表示範囲が同じでもローソク足と波動の高安値を確認する
     * @param fromReused 価格と履歴を照合済みの分析再利用時にtrue。確定足の再取得期限は延長しない。
     * @param fromReusePrice 同一足で表示範囲が変わらず、固定価格軸の照合期限内ならtrue。
     * @return 価格軸を更新した場合true
     */
    bool update(ElliotAll *fromElliotAll, bool fromForce = false, const bool fromReused = false,
            const bool fromReusePrice = false) {
        DrawSyncScope syncScope(syncFit);
        this.unchangedView = false;
        if (!this.isEnabledValue || fromElliotAll == NULL) {
            return false;
        }

        if (this.useLabelClamp) {
            return true;
        }

        // 波動・足の高安・画面が照合済みなら、可視範囲も読み直さない。
        // 固定解除と価格履歴の期限は、再利用中でも必ず確認する。
        if (!fromForce && fromReused && fromReusePrice && this.viewState.hasAppliedView()
                && this.rateCache.hasFreshRange() && this.scale.isFixedMode()) {
            this.unchangedView = true;

            return false;
        }

        ElliotFitCalculationResult result = {};
        ulong started = GetMicrosecondCount();
        bool viewChanged = this.viewState.isChartViewChanged(result.firstVisibleBar, result.visibleBars,
            result.chartHeight, this.scale, fromReusePrice);
        DrawWorkload::recordStatus(fitViewUs, fitViewMaxUs, GetMicrosecondCount() - started);
        // 表示価格が同じまま固定モードだけを手動変更した場合も、従来の価格軸を復元する。
        if (!fromForce && !viewChanged && this.scale.isFixedMode()
                && (!fromReused || this.rateCache.hasFreshRange())) {
            this.unchangedView = true;

            return false;
        }

        // 計算後は反映成功まで高さを無効にするため、差分適用の可否を先に確定する。
        bool allowDiff = this.viewState.hasAppliedView();
        this.calculateFixedRange(fromElliotAll, result, true, !viewChanged);
        if (result.status != elliotFitApply) {
            this.unchangedView = result.status == elliotFitReused;

            return result.status == elliotFitMoved;
        }

        started = GetMicrosecondCount();
        bool applied = this.scale.applyFixedRange(this.logger, result.fixedMin, result.fixedMax, allowDiff);
        DrawWorkload::recordStatus(fitApplyUs, fitApplyMaxUs, GetMicrosecondCount() - started);
        if (!applied) {
            return false;
        }

        this.viewState.saveChartView(fromElliotAll.marketContext.symbolName, result.firstVisibleBar, result.visibleBars,
            result.chartHeight, result.fixedMin, result.fixedMax);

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
     * 前回の照合で表示が一致した場合だけ、待機中の補完確認を減らす。
     */
    bool hasUnchangedView() const { return this.unchangedView; }

    /**
     * 価格履歴の再計算後は同じ最新足でも確定足の範囲を取得し直す。
     */
    void invalidateRates() {
        this.unchangedView = false;
        this.rateCache.invalidateRates();
    }

private:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /** 直前に表示範囲の一致を確認できた場合true。再計算の失敗とは区別する。 */
    bool unchangedView;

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
     * 画面の位置と価格を照合し、必要な場合だけ余白を加えた固定範囲を求める。
     * @param result 表示位置の入力と、価格軸の適用可否・上下限の出力。
     * @param fromChartViewReady 表示位置を取得済みの場合true。
     * @param fromCanReuse 前回の固定範囲を利用できる場合true。
     */
    void calculateFixedRange(ElliotAll *fromElliotAll, ElliotFitCalculationResult &result,
            const bool fromChartViewReady = false, const bool fromCanReuse = false) {
        result.status = elliotFitFailed;
        if (!fromChartViewReady) {
            this.viewState.readGeometry(result.firstVisibleBar, result.visibleBars, result.chartHeight);
        }

        if (result.firstVisibleBar < 0 || result.visibleBars <= 0 || result.chartHeight <= 0) {
            return;
        }

        int rightVisibleBar = result.firstVisibleBar - result.visibleBars + 1;

        if (rightVisibleBar < 0) {
            rightVisibleBar = 0;
        }

        double priceMin = 0;
        double priceMax = 0;

        ulong started = GetMicrosecondCount();
        bool ready = this.rateCache.getVisibleRateRange(
                this.logger,
                fromElliotAll.marketContext,
                rightVisibleBar,
                result.firstVisibleBar,
                priceMin,
                priceMax
        );
        DrawWorkload::recordStatus(fitRatesUs, fitRatesMaxUs, GetMicrosecondCount() - started);
        if (!ready) {
            return;
        }

        int layoutHigherTimeFrameDisplayCount =
            this.rangeCalculator.getLayoutHigherTimeFrameDisplayCount(fromElliotAll, this.higherTimeFrameDisplayCount);

        this.rangeCalculator.addVisibleElliotRange(
            fromElliotAll,
            rightVisibleBar,
            result.firstVisibleBar,
            priceMin,
            priceMax,
            layoutHigherTimeFrameDisplayCount,
            this.rateCache.getLeftTime()
        );

        if (fromCanReuse && this.viewState.canReuseFixedRange(priceMin, priceMax, layoutHigherTimeFrameDisplayCount,
                this.scale)) {
            result.status = elliotFitReused;

            return;
        }

        if (fromChartViewReady && !fromCanReuse && this.viewState.reuseHorizontalView(result.firstVisibleBar,
                result.visibleBars, result.chartHeight, priceMin, priceMax, layoutHigherTimeFrameDisplayCount, this.scale)) {
            result.status = elliotFitMoved;

            return;
        }

        if (!this.rangeCalculator.addPadding(priceMin, priceMax, layoutHigherTimeFrameDisplayCount,
                result.chartHeight, result.fixedMin, result.fixedMax)) {
            return;
        }

        this.viewState.beginApply(priceMin, priceMax, layoutHigherTimeFrameDisplayCount);
        result.status = elliotFitApply;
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
