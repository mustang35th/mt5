//+------------------------------------------------------------------+
//|                                             JpyPipConversion.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_JPY_PIP_CONVERSION_MQH
#define MSTNG_JPY_PIP_CONVERSION_MQH

/**
 * 保存時の決済通貨からJPYへの換算情報。相場の再取得は行わない。
 */
struct JpyPipConversion {
    /** UNRECORDED・UNAVAILABLE・IDENTITY・DIRECT_BID・INVERSE_ASK。 */
    string status;

    /** 決済通貨1単位あたりのJPY。逆ペアの場合も反転済み。 */
    double rate;

    /** 対象銘柄の1pip価格幅。 */
    double pipSize;

    /** 使用した気配のサーバー時刻。固定換算の場合は0。 */
    datetime rateTime;

    /** レート取得を試みた保存時のサーバー時刻。 */
    datetime capturedTime;

    /** 気配を取得したシンボル名。固定換算の場合はJPY。 */
    string symbolName;

    /**
     * 未記録状態を初期化する。
     */
    JpyPipConversion() { this.clear(); }

    /**
     * 前の記録を破棄する。
     */
    void clear() {
        this.status = "UNRECORDED";
        this.rate = 0;
        this.pipSize = 0;
        this.rateTime = 0;
        this.capturedTime = 0;
        this.symbolName = "";
    }

    /**
     * 保存値の数値・時刻・取得方法が整合するか確認する。
     */
    bool isValid() const {
        if (!MathIsValidNumber(this.rate) || this.rate <= 0 || this.rate == EMPTY_VALUE
                || !MathIsValidNumber(this.pipSize) || this.pipSize <= 0 || this.pipSize == EMPTY_VALUE
                || this.capturedTime <= 0 || this.symbolName == "") {
            return false;
        }

        if (this.status == "IDENTITY") {
            return this.rate == 1 && this.symbolName == "JPY" && this.rateTime == 0;
        }

        return (this.status == "DIRECT_BID" || this.status == "INVERSE_ASK")
            && this.rateTime > 0 && this.rateTime <= this.capturedTime;
    }

    /**
     * 保存pipsを円建ての1pip価格幅0.01で換算する。符号と0を維持する。
     */
    bool convert(const double fromPips, double &fromResult) const {
        fromResult = 0;
        if (!this.isValid() || !MathIsValidNumber(fromPips) || fromPips == EMPTY_VALUE) {
            return false;
        }

        fromResult = fromPips * this.pipSize * this.rate / 0.01;

        return MathIsValidNumber(fromResult) && fromResult != EMPTY_VALUE;
    }
};

#endif
