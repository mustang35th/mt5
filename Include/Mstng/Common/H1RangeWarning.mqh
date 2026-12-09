//+------------------------------------------------------------------+
//|                                               H1RangeWarning.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_MQH
#define MSTNG_H1_RANGE_WARNING_MQH

#include <Mstng\Common\JpyPipConversion.mqh>

/**
 * 固定JPY値幅、または同じ銘柄・親波番号の全期間参考統計を注意に使用する。
 */
enum H1RangeWarningMode {
    H1_RANGE_WARNING_FIXED_JPY = 0, // 固定JPY換算pips（従来方式）
    H1_RANGE_WARNING_P50 = 1,       // 親波・中央値（P50）
    H1_RANGE_WARNING_P75 = 2,       // 親波・P75
    H1_RANGE_WARNING_P90 = 3        // 親波・P90
};

/**
 * H1値幅による同方向エントリーの注意。売買条件には使用しない。
 */
struct H1RangeWarning {
    /** UNRECORDED・OFF・UNKNOWN・NOT_APPLICABLE・CLEAR・WARN。 */
    string status;

    /** 注意表示を有効にした場合true。 */
    bool enabled;

    /** 注意の閾値。固定方式はJPY換算pips、統計方式は元通貨pips。 */
    double threshold;

    /** H1RangeWarningMode。旧保存値は固定JPY方式。 */
    int mode;

    /** 比較した親波番号。未取得は-1。 */
    int parentWaveIndex;

    /** 採用した統計の件数。 */
    int sampleCount;

    /** 採用した統計の期間。MT5サーバー時刻。 */
    string statisticsPeriod;

    /** 親波値幅の中央値。元通貨pips。 */
    double p50;

    /** 親波値幅のP75。元通貨pips。 */
    double p75;

    /** 親波値幅のP90。元通貨pips。 */
    double p90;

    /** 売買方向。買い1、売り-1、未取得0。 */
    int entryDirection;

    /** 採用H1波動方向。上昇1、下降-1、未取得0。 */
    int waveDirection;

    /** 元銘柄の値幅を取得できた場合true。 */
    bool hasPips;

    /** 元銘柄の絶対値pips。固定方式はポイント間、統計方式は親区間全体。 */
    double pips;

    /** JPY換算値幅を取得できた場合true。 */
    bool hasJpyPips;

    /** JPY換算したポイント間値幅。 */
    double jpyPips;

    /** 同じ判定に使った換算レート。保存時は親アラートにも共用する。 */
    JpyPipConversion conversion;

    /**
     * 未記録状態を初期化する。
     */
    H1RangeWarning() { this.clear(); }

    /**
     * 前回の判定・入力値を消去する。
     */
    void clear() {
        this.status = "UNRECORDED";
        this.enabled = false;
        this.threshold = 0;
        this.mode = H1_RANGE_WARNING_FIXED_JPY;
        this.parentWaveIndex = -1;
        this.sampleCount = 0;
        this.statisticsPeriod = "";
        this.p50 = 0;
        this.p75 = 0;
        this.p90 = 0;
        this.entryDirection = 0;
        this.waveDirection = 0;
        this.hasPips = false;
        this.pips = 0;
        this.hasJpyPips = false;
        this.jpyPips = 0;
        this.conversion.clear();
    }

    /**
     * 取得済みの方向・値幅・レートだけで注意を判定する。
     */
    void evaluate() {
        this.status = "OFF";
        this.hasJpyPips = false;
        this.jpyPips = 0;
        if (!this.enabled) {
            return;
        }

        this.status = "UNKNOWN";
        if (this.mode != H1_RANGE_WARNING_FIXED_JPY) {
            this.evaluateStatistics();

            return;
        }

        if (!MathIsValidNumber(this.threshold) || this.threshold <= 0 || this.threshold == EMPTY_VALUE
                || (this.entryDirection != 1 && this.entryDirection != -1)
                || (this.waveDirection != 1 && this.waveDirection != -1) || !this.hasPips
                || !MathIsValidNumber(this.pips) || this.pips < 0 || this.pips == EMPTY_VALUE) {
            return;
        }
        if (!this.conversion.convert(this.pips, this.jpyPips)) {
            this.jpyPips = 0;
            return;
        }

        this.hasJpyPips = true;
        this.status = "CLEAR";
        if (this.waveDirection == this.entryDirection && this.jpyPips >= this.threshold) {
            this.status = "WARN";
        }
    }

    /**
     * 注意1・該当なしまたはOFFは0・未記録または判定不能は-1を返す。
     */
    int flag() const {
        if (this.status == "WARN") {
            return 1;
        }
        if (this.status == "CLEAR" || this.status == "OFF") {
            return 0;
        }

        return -1;
    }

    /**
     * inputと保存値に対応する方式名を返す。
     */
    string modeText() const {
        if (this.mode == H1_RANGE_WARNING_P50) {
            return "P50";
        }

        if (this.mode == H1_RANGE_WARNING_P75) {
            return "P75";
        }

        if (this.mode == H1_RANGE_WARNING_P90) {
            return "P90";
        }

        return "固定JPY";
    }

    /**
     * 保存済みの親区間値幅と統計だけで比較する。換算レートは必要としない。
     */
    void evaluateStatistics() {
        if (this.mode < H1_RANGE_WARNING_P50 || this.mode > H1_RANGE_WARNING_P90) {
            return;
        }

        if (this.parentWaveIndex >= 0 && this.parentWaveIndex != 1
                && this.parentWaveIndex != 3 && this.parentWaveIndex != 5) {
            this.status = "NOT_APPLICABLE";

            return;
        }

        if (this.parentWaveIndex < 0 || this.sampleCount <= 0 || this.statisticsPeriod == ""
                || !this.hasPips || !MathIsValidNumber(this.pips) || this.pips < 0 || this.pips == EMPTY_VALUE
                || !MathIsValidNumber(this.p50) || this.p50 <= 0 || this.p50 == EMPTY_VALUE
                || !MathIsValidNumber(this.p75) || this.p75 < this.p50 || this.p75 == EMPTY_VALUE
                || !MathIsValidNumber(this.p90) || this.p90 < this.p75 || this.p90 == EMPTY_VALUE
                || (this.entryDirection != 1 && this.entryDirection != -1)
                || (this.waveDirection != 1 && this.waveDirection != -1)) {
            return;
        }

        double expectedThreshold = this.p75;
        if (this.mode == H1_RANGE_WARNING_P50) {
            expectedThreshold = this.p50;
        } else if (this.mode == H1_RANGE_WARNING_P90) {
            expectedThreshold = this.p90;
        }

        if (!MathIsValidNumber(this.threshold) || this.threshold != expectedThreshold) {
            return;
        }

        this.status = "CLEAR";
        if (this.waveDirection == this.entryDirection && this.pips >= this.threshold) {
            this.status = "WARN";
        }
    }

    /**
     * 注意なしと判定不能を区別した表示文言を返す。
     */
    string text() const {
        if (this.status == "" || this.status == "UNRECORDED") {
            return "H1値幅注意：未記録";
        }
        if (this.status == "OFF") {
            return "H1値幅注意：OFF";
        }
        if (this.status == "UNKNOWN") {
            if (this.mode != H1_RANGE_WARNING_FIXED_JPY) {
                return "H1値幅注意：判定不能（" + this.modeText() + " / 方向・親区間・統計を確認）";
            }

            return "H1値幅注意：判定不能（方向・値幅・換算レートを確認）";
        }

        if (this.status == "NOT_APPLICABLE") {
            return "H1値幅注意：比較対象外（親1・3・5のみ）";
        }

        string direction = "▲";
        if (this.waveDirection < 0) {
            direction = "▼";
        }

        string result = "H1値幅注意：該当なし";
        if (this.status == "WARN") {
            result = "注意：H1値幅大・同方向エントリー注意";
        }

        if (this.mode != H1_RANGE_WARNING_FIXED_JPY) {
            return result + " / H1 親第" + IntegerToString(this.parentWaveIndex) + "波 " + direction
                + " " + DoubleToString(this.pips, 1) + " pips / 閾値 " + this.modeText()
                + " " + DoubleToString(this.threshold, 1) + " pips"
                + "\n中央値（P50） " + DoubleToString(this.p50, 1) + " / P75 " + DoubleToString(this.p75, 1)
                + " / P90 " + DoubleToString(this.p90, 1) + " / 件数 " + IntegerToString(this.sampleCount)
                + "\n集計期間 " + this.statisticsPeriod + "（SRV） / 通常pips（JPY換算なし）"
                + "\n全期間の参考統計。通知日時までの集計ではありません。";
        }

        return result + " / H1 " + direction + " " + DoubleToString(this.jpyPips, 1)
            + " JPY pips / 閾値 " + DoubleToString(this.threshold, 1);
    }
};

#endif
