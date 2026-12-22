//+------------------------------------------------------------------+
//|                                     ElliotFitScaleController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_SCALE_CONTROLLER_MQH
#define MSTNG_ELLIOT_FIT_SCALE_CONTROLLER_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 上下FITで変更する価格軸の設定を保持し、反映・解除を行う。
 * 復元に失敗したときは保存済みの設定を次の試行まで保持する。
 */
class ElliotFitScaleController {
public:
    /**
     * 操作対象チャートを指定し、価格軸を未保存の状態にする。
     */
    ElliotFitScaleController(const long fromChartId) {
        this.chartId = fromChartId;
        this.isOriginalScaleSaved = false;
        this.originalScaleFix = false;
        this.originalScaleFix11 = false;
        this.originalScalePointsPerBar = false;
        this.originalFixedMax = 0;
        this.originalFixedMin = 0;
        this.originalPointsPerBar = 0;
    }

    /**
     * 上下FIT適用前の価格軸設定を保存する。
     *
     * @return 保存できた場合true
     */
    bool saveOriginalScale(Logger &fromLogger) {
        if (this.isOriginalScaleSaved) {
            return true;
        }

        long scaleFix = 0;
        long scaleFix11 = 0;
        long scalePointsPerBar = 0;

        if (!DrawSyncTiming::chartInteger(this.chartId, CHART_SCALEFIX, 0, scaleFix)) {
            fromLogger.error(__FUNCTION__, "ChartGetInteger CHART_SCALEFIX failed");

            return false;
        }

        if (!DrawSyncTiming::chartInteger(this.chartId, CHART_SCALEFIX_11, 0, scaleFix11)) {
            fromLogger.error(__FUNCTION__, "ChartGetInteger CHART_SCALEFIX_11 failed");

            return false;
        }

        if (!DrawSyncTiming::chartInteger(this.chartId, CHART_SCALE_PT_PER_BAR, 0, scalePointsPerBar)) {
            fromLogger.error(__FUNCTION__, "ChartGetInteger CHART_SCALE_PT_PER_BAR failed");

            return false;
        }

        if (!DrawSyncTiming::chartDouble(this.chartId, CHART_FIXED_MAX, 0, this.originalFixedMax)) {
            fromLogger.error(__FUNCTION__, "ChartGetDouble CHART_FIXED_MAX failed");

            return false;
        }

        if (!DrawSyncTiming::chartDouble(this.chartId, CHART_FIXED_MIN, 0, this.originalFixedMin)) {
            fromLogger.error(__FUNCTION__, "ChartGetDouble CHART_FIXED_MIN failed");

            return false;
        }

        if (!DrawSyncTiming::chartDouble(this.chartId, CHART_POINTS_PER_BAR, 0, this.originalPointsPerBar)) {
            fromLogger.error(__FUNCTION__, "ChartGetDouble CHART_POINTS_PER_BAR failed");

            return false;
        }

        this.originalScaleFix = (bool)scaleFix;
        this.originalScaleFix11 = (bool)scaleFix11;
        this.originalScalePointsPerBar = (bool)scalePointsPerBar;
        this.isOriginalScaleSaved = true;

        return true;
    }

    /**
     * 手動解除・等倍表示・バー単位の固定に切り替わっていないことを確認する。
     * 取得に失敗した場合は固定モードを設定し直す。
     */
    bool isFixedMode() {
        long mode = 0;

        return DrawChartViewCache::getInteger(this.chartId, CHART_SCALEFIX, 0, mode) && mode != 0
            && DrawChartViewCache::getInteger(this.chartId, CHART_SCALEFIX_11, 0, mode) && mode == 0
            && DrawChartViewCache::getInteger(this.chartId, CHART_SCALE_PT_PER_BAR, 0, mode) && mode == 0;
    }

    /**
     * 固定価格範囲をチャートへ適用する。
     *
     * @param fromFixedMin 固定下限価格
     * @param fromFixedMax 固定上限価格
     * @param fromAllowDiff 固定モードが一致する通常更新で差分適用を許可する場合true
     * @return 適用できた場合true
     */
    bool applyFixedRange(Logger &fromLogger, double fromFixedMin, double fromFixedMax, const bool fromAllowDiff = false) {
        if (!MathIsValidNumber(fromFixedMin)
                || !MathIsValidNumber(fromFixedMax)
                || fromFixedMax <= fromFixedMin) {
            return false;
        }

        double currentMin = 0;
        double currentMax = 0;
        bool minReady = DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MIN, 0, currentMin);
        bool fixedMode = fromAllowDiff && minReady
            && DrawChartViewCache::getDouble(this.chartId, CHART_PRICE_MAX, 0, currentMax)
            && currentMax > currentMin && this.isFixedMode();
        bool changeMin = !fixedMode || currentMin != fromFixedMin;
        bool changeMax = !fixedMode || currentMax != fromFixedMax;
        if (!changeMin && !changeMax) {
            return true;
        }

        if (fixedMode) {
            DrawChartViewCache::invalidatePriceRange();
        } else {
            DrawChartViewCache::invalidate();
            if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALEFIX_11, false))) {
                fromLogger.error(__FUNCTION__, "ChartSetInteger CHART_SCALEFIX_11 failed");

                return false;
            }

            if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALE_PT_PER_BAR, false))) {
                fromLogger.error(__FUNCTION__, "ChartSetInteger CHART_SCALE_PT_PER_BAR failed");

                return false;
            }

            if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALEFIX, true))) {
                fromLogger.error(__FUNCTION__, "ChartSetInteger CHART_SCALEFIX failed");

                return false;
            }
        }

        // 現在レンジより下側へ大きく移動する場合は、下限から設定する。
        if (fromFixedMax <= currentMin) {
            if (changeMin && !DrawSyncTiming::command(ChartSetDouble(this.chartId, CHART_FIXED_MIN, fromFixedMin))) {
                fromLogger.error(__FUNCTION__, "ChartSetDouble CHART_FIXED_MIN failed");

                return false;
            }

            if (changeMax && !DrawSyncTiming::command(ChartSetDouble(this.chartId, CHART_FIXED_MAX, fromFixedMax))) {
                fromLogger.error(__FUNCTION__, "ChartSetDouble CHART_FIXED_MAX failed");

                return false;
            }
        } else {
            if (changeMax && !DrawSyncTiming::command(ChartSetDouble(this.chartId, CHART_FIXED_MAX, fromFixedMax))) {
                fromLogger.error(__FUNCTION__, "ChartSetDouble CHART_FIXED_MAX failed");

                return false;
            }

            if (changeMin && !DrawSyncTiming::command(ChartSetDouble(this.chartId, CHART_FIXED_MIN, fromFixedMin))) {
                fromLogger.error(__FUNCTION__, "ChartSetDouble CHART_FIXED_MIN failed");

                return false;
            }
        }

        return true;
    }

    /**
     * 固定表示を解除して元の価格軸を復元し、全設定の成功後だけ保存状態を解除する。
     */
    bool restore(Logger &fromLogger) {
        if (!this.isOriginalScaleSaved) {
            return true;
        }

        DrawChartViewCache::invalidate();
        bool isRestored = true;

        if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALEFIX, false))) {
            fromLogger.error(__FUNCTION__, "restore CHART_SCALEFIX false failed");
            isRestored = false;
        }

        if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALEFIX_11, false))) {
            fromLogger.error(__FUNCTION__, "restore CHART_SCALEFIX_11 false failed");
            isRestored = false;
        }

        if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALE_PT_PER_BAR, false))) {
            fromLogger.error(__FUNCTION__, "restore CHART_SCALE_PT_PER_BAR false failed");
            isRestored = false;
        }

        if (this.originalScaleFix) {
            if (!this.applyFixedRange(fromLogger, this.originalFixedMin, this.originalFixedMax)) {
                fromLogger.error(__FUNCTION__, "restore fixed range failed");
                isRestored = false;
            }
        }

        if (this.originalScaleFix11) {
            if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALEFIX_11, true))) {
                fromLogger.error(__FUNCTION__, "restore CHART_SCALEFIX_11 true failed");
                isRestored = false;
            }
        }

        if (this.originalScalePointsPerBar) {
            if (!DrawSyncTiming::command(ChartSetInteger(this.chartId, CHART_SCALE_PT_PER_BAR, true))) {
                fromLogger.error(__FUNCTION__, "restore CHART_SCALE_PT_PER_BAR true failed");
                isRestored = false;
            }

            if (!DrawSyncTiming::command(ChartSetDouble(this.chartId, CHART_POINTS_PER_BAR, this.originalPointsPerBar))) {
                fromLogger.error(__FUNCTION__, "restore CHART_POINTS_PER_BAR failed");
                isRestored = false;
            }
        }

        if (!isRestored) {
            return false;
        }

        this.isOriginalScaleSaved = false;

        return true;
    }

private:
    /** 操作対象のチャートID。 */
    long chartId;

    /** 変更前の価格軸設定を保存済みの場合true。 */
    bool isOriginalScaleSaved;

    /** 変更前の固定価格軸設定。 */
    bool originalScaleFix;

    /** 変更前の1:1固定価格軸設定。 */
    bool originalScaleFix11;

    /** 変更前のpoints-per-bar価格軸設定。 */
    bool originalScalePointsPerBar;

    /** 変更前の固定上限価格。 */
    double originalFixedMax;

    /** 変更前の固定下限価格。 */
    double originalFixedMin;

    /** 変更前の1バー当たりポイント数。 */
    double originalPointsPerBar;
};

#endif // MSTNG_ELLIOT_FIT_SCALE_CONTROLLER_MQH
