//+------------------------------------------------------------------+
//|                                  ZigZagElliotMonitorPriority.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_PRIORITY_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_PRIORITY_MQH

#include <Mstng\Common\H1RangeWarning.mqh>

/**
 * ENTRY候補の表示優先度。採用H1親波の値幅と同じ銘柄・波番号の統計を値で保持する。
 * M1の閾値未満、閾値以上、比較不能の順。同区分ではスプレッド/P50を比較する。
 * 売買条件や利益予測には使用しない。
 */
struct ZigZagElliotMonitorPriority {
    /** H1親波と参考統計を比較できる場合true。 */
    bool available;

    /** 親波番号。 */
    int parentNumber;

    /** 採用したH1親区間全体の値幅。元通貨pips。 */
    double rangePips;

    /** 同じ親波番号の中央値。元通貨pips。 */
    double p50;

    /** M1のENTRY判定に使う閾値。元通貨pips。 */
    double threshold;

    /** 選定理由に表示する閾値方式。 */
    string thresholdLabel;

    /** 選定直前に取得したスプレッド。元通貨pips。未確認は-1。 */
    double spreadPips;

    /**
     * 候補の比較値を初期化する。
     */
    void reset() {
        this.available = false;
        this.parentNumber = -1;
        this.rangePips = 0.0;
        this.p50 = 0.0;
        this.threshold = 0.0;
        this.thresholdLabel = "";
        this.spreadPips = -1.0;
    }

    /**
     * 注意フラグのCLEARには依存せず、実際の親値幅と統計の有無を確認する。
     */
    void capture(const H1RangeWarning &fromRange) {
        this.reset();
        this.parentNumber = fromRange.parentWaveIndex;
        this.rangePips = fromRange.pips;
        this.p50 = fromRange.p50;
        this.threshold = fromRange.threshold;
        this.thresholdLabel = fromRange.modeText();
        this.available = fromRange.hasPips && fromRange.sampleCount > 0
            && (this.parentNumber == 1 || this.parentNumber == 3 || this.parentNumber == 5)
            && MathIsValidNumber(this.rangePips) && this.rangePips >= 0.0 && this.rangePips != EMPTY_VALUE
            && MathIsValidNumber(this.p50) && this.p50 > 0.0 && this.p50 != EMPTY_VALUE
            && MathIsValidNumber(this.threshold) && this.threshold >= this.p50 && this.threshold != EMPTY_VALUE;
    }

    /**
     * 比較不能を閾値未満として扱わない。
     */
    int getCategory() const {
        if (!this.available) {
            return 2;
        }

        if (this.rangePips < this.threshold) {
            return 0;
        }

        return 1;
    }

    /**
     * 同じ区分・同じ負担率では直前に表示した通貨を維持し、最後は正規名順で決める。
     * 比較不能同士では異なる銘柄の生pipsを比較しない。
     */
    bool comesBefore(const ZigZagElliotMonitorPriority &fromOther, const string fromSymbol,
            const string fromOtherSymbol, const string fromDisplayedSymbol) const {
        int category = this.getCategory();
        int otherCategory = fromOther.getCategory();
        if (category != otherCategory) {
            return category < otherCategory;
        }

        if (this.available) {
            double difference = this.spreadPips / this.p50 - fromOther.spreadPips / fromOther.p50;
            if (MathAbs(difference) > 0.000000001) {
                return difference < 0.0;
            }
        }

        if (fromSymbol == fromDisplayedSymbol || fromOtherSymbol == fromDisplayedSymbol) {
            return fromSymbol == fromDisplayedSymbol;
        }

        return StringCompare(fromSymbol, fromOtherSymbol) < 0;
    }

    /**
     * 選定に使った実数値を表示する。
     */
    string getReason() const {
        if (!this.available) {
            return "H1統計比較不能（後順位）";
        }

        string category = this.thresholdLabel + "未満";
        if (this.getCategory() == 1) {
            category = this.thresholdLabel + "以上";
        }

        string burden = "未確認";
        if (this.spreadPips >= 0.0) {
            burden = StringFormat("%.2f%%", this.spreadPips / this.p50 * 100.0);
        }

        return StringFormat("H1親%d %s %.1f / %.1fp ・ spread/P50 %s",
            this.parentNumber, category, this.rangePips, this.threshold, burden);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_PRIORITY_MQH
