//+------------------------------------------------------------------+
//|                                   ElliotLabelViewDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_VIEW_DIAGNOSTICS_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_VIEW_DIAGNOSTICS_MQH

#include <Mstng\Draw\Wave\Label\ElliotLabelCoordinateCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 波動ラベルの座標キャッシュを準備する前後の表示条件を比較する。
 * 診断のためのチャート問い合わせは追加しない。
 */
class ElliotLabelViewDiagnostics {
public:
    /**
     * キャッシュ更新前の表示条件と価格系列を退避する。
     */
    void capture(ElliotLabelCoordinateCache &fromPoints, const datetime fromLatest, const int fromCount) {
        this.previousKey = fromPoints.getProjectionKey();
        this.previousFirst = fromPoints.getFirstVisibleBar();
        this.previousMinimum = 0.0;
        this.previousMaximum = 0.0;
        fromPoints.getPriceRange(this.previousMinimum, this.previousMaximum);

        this.latestBar = fromLatest;
        this.barCount = fromCount;
    }

    /**
     * 表示条件と価格系列で同時に発生した変化をすべて記録する。
     */
    void recordViewChange(ElliotLabelCoordinateCache &fromPoints, const datetime fromLatest, const int fromCount,
            WaveDrawTiming &fromTiming) {
        double minimum = 0.0;
        double maximum = 0.0;
        if (!fromPoints.getPriceRange(minimum, maximum)) {
            fromTiming.labelCache.invalid = 1;

            return;
        }

        if (this.previousKey == "") {
            fromTiming.labelCache.cold = 1;

            return;
        }

        if (this.previousKey != fromPoints.getProjectionKey()) {
            fromTiming.labelCache.view = 1;
        }
        if (this.previousMinimum != minimum || this.previousMaximum != maximum) {
            fromTiming.labelCache.price = 1;
        }
        if (this.previousFirst != fromPoints.getFirstVisibleBar()) {
            fromTiming.labelCache.first = 1;
        }

        if (this.latestBar != fromLatest) {
            fromTiming.labelCache.bar = 1;
        }
        if (this.barCount != fromCount) {
            fromTiming.labelCache.bars = 1;
        }
    }

private:
    /** 前回の表示条件キー。 */
    string previousKey;

    /** 前回の左端の足番号。 */
    long previousFirst;

    /** 前回の価格下限。 */
    double previousMinimum;

    /** 前回の価格上限。 */
    double previousMaximum;

    /** 前回の最新足時刻。 */
    datetime latestBar;

    /** 前回の履歴本数。 */
    int barCount;
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_VIEW_DIAGNOSTICS_MQH
