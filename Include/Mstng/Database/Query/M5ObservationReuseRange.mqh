//+------------------------------------------------------------------+
//|                                      M5ObservationReuseRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_REUSE_RANGE_MQH
#define MSTNG_M5_OBSERVATION_REUSE_RANGE_MQH

/**
 * 表示範囲変更時に再利用できる保存M5観測の半開区間。両端が0の場合は全範囲を再取得する。
 */
struct M5ObservationReuseRange {
    /** 再利用する先頭時刻。 */
    datetime startTime;

    /** 再利用する区間の終了時刻（含まない）。 */
    datetime endTime;

    /**
     * 今回の表示範囲と前回の確定済み範囲が重なる部分だけを残す。
     */
    void prepare(const datetime fromStart, const datetime fromEnd,
            const datetime fromLoadedStart, const datetime fromReusableEnd) {
        this.startTime = (datetime)MathMax(fromStart, fromLoadedStart);
        this.endTime = (datetime)MathMin(fromEnd, fromReusableEnd);
        if (!this.isAvailable()) {
            this.clear();
        }
    }

    /**
     * 開始と終了が確定し、再利用可能な長さがある場合true。
     */
    bool isAvailable() const {
        return this.startTime > 0 && this.startTime < this.endTime;
    }

    /**
     * 前回の表示から引き継ぐ時刻ならtrue。
     */
    bool contains(const datetime fromTime) const {
        return this.isAvailable() && fromTime >= this.startTime && fromTime < this.endTime;
    }

    /**
     * 参照元の変更や履歴補完などで再利用を取り消す。
     */
    void clear() {
        this.startTime = 0;
        this.endTime = 0;
    }
};

#endif // MSTNG_M5_OBSERVATION_REUSE_RANGE_MQH
