//+------------------------------------------------------------------+
//|                                     ElliotChartWaveSelection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CHART_WAVE_SELECTION_MQH
#define MSTNG_ELLIOT_CHART_WAVE_SELECTION_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 同じ判定の元波動と補正波動を表示足の間だけ借用する。
 * 元波動は分析結果ストア、補正波動は判定側が所有する。
 */
class ElliotChartWaveSelection {
public:
    /**
     * 通常分析を表示する状態で開始する。
     */
    ElliotChartWaveSelection() {
        this.clear();
    }

    /**
     * 判定で採用された波動を初期表示にする。
     */
    void begin(ElliotAll *fromOriginal, ElliotAll *fromCorrected, const string fromLabel) {
        this.original = fromOriginal;
        this.corrected = fromCorrected;
        this.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        this.label = fromLabel;
        this.showOriginal = false;
    }

    /**
     * 所有側の再利用・破棄前に参照を外す。
     */
    void clear() {
        this.original = NULL;
        this.corrected = NULL;
        this.barTime = 0;
        this.label = "";
        this.showOriginal = false;
    }

    /**
     * 補正を保持している足の開始時刻を返す。通常時は0。
     */
    datetime getBarTime() const { return this.barTime; }

    /**
     * 選択する波動が変化したときだけ再描画を要求する。
     */
    bool selectOriginal(const bool fromOriginal) {
        if (this.barTime == 0 || this.showOriginal == fromOriginal) {
            return false;
        }

        this.showOriginal = fromOriginal;

        return true;
    }

    /**
     * 波動描画と上下FITで同じ結果を参照する。
     */
    ElliotAll *resolve(ElliotAll *fromLive) const {
        if (this.barTime == 0 || fromLive == NULL || !fromLive.isAnalysisSucceeded || fromLive.elliotCurrent == NULL
                || fromLive.elliotCurrent.currentOhlcBarTime != this.barTime
                || fromLive.marketContext.timeFrame != this.original.marketContext.timeFrame
                || fromLive.marketContext.symbolName != this.original.marketContext.symbolName) {
            return fromLive;
        }

        if (this.showOriginal) {
            return this.original;
        }

        return this.corrected;
    }

    /**
     * 元を選択中も補正対象と変化方向を明示する。
     */
    string status(ElliotAll *fromWaves) const {
        if (this.barTime == 0 || (fromWaves != this.original && fromWaves != this.corrected)) {
            return "";
        }

        if (this.showOriginal) {
            return "元（補正 " + this.label + "）";
        }

        return "補正 " + this.label;
    }

private:
    /** 判定時の元波動。 */
    ElliotAll *original;

    /** 採用された補正後の波動。 */
    ElliotAll *corrected;

    /** 表示足の開始時刻。 */
    datetime barTime;

    /** 対象時間足と補正方向。 */
    string label;

    /** 現在パネルで元波動を選択中か。 */
    bool showOriginal;
};

#endif
