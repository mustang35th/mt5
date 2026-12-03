//+------------------------------------------------------------------+
//|                                               H1RangeWarning.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_MQH
#define MSTNG_H1_RANGE_WARNING_MQH

#include <Mstng\Common\JpyPipConversion.mqh>

/**
 * H1ポイント間値幅による同方向エントリーの注意。売買条件には使用しない。
 */
struct H1RangeWarning {
    /** UNRECORDED・OFF・UNKNOWN・CLEAR・WARN。 */
    string status;

    /** 注意表示を有効にした場合true。 */
    bool enabled;

    /** 注意の閾値。JPY換算pips。 */
    double threshold;

    /** 売買方向。買い1、売り-1、未取得0。 */
    int entryDirection;

    /** 採用H1波動方向。上昇1、下降-1、未取得0。 */
    int waveDirection;

    /** 元銘柄の値幅を取得できた場合true。 */
    bool hasPips;

    /** 元銘柄のポイント間値幅。絶対値pips。 */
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
            return "H1値幅注意：判定不能（方向・値幅・換算レートを確認）";
        }

        string direction = "▲";
        if (this.waveDirection < 0) {
            direction = "▼";
        }

        string result = "H1値幅注意：該当なし";
        if (this.status == "WARN") {
            result = "注意：H1値幅大・同方向エントリー注意";
        }

        return result + " / H1 " + direction + " " + DoubleToString(this.jpyPips, 1)
            + " JPY pips / 閾値 " + DoubleToString(this.threshold, 1);
    }
};

#endif
