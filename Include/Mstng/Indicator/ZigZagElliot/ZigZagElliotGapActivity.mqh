//+------------------------------------------------------------------+
//|                                      ZigZagElliotGapActivity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_GAP_ACTIVITY_MQH
#define MSTNG_ZIGZAG_ELLIOT_GAP_ACTIVITY_MQH

/**
 * 通常Timerの間にOnCalculateで観測したティック出来高と未処理足を記録する。
 * チャートの入力配列だけを参照し、履歴要求や売買判定は行わない。
 */
class ZigZagElliotGapActivity {
public:
    /**
     * 初期化・時計逆行時に差分の起点も破棄する。
     */
    void reset() {
        this.lastBar = 0;
        this.lastVolume = -1;
        this.lastProcessed = 0;
        this.pendingBars = -1;
        this.beginWindow();
    }

    /**
     * 通常Timer間の集計を開始する。出来高の比較には直近の観測を引き継ぐ。
     */
    void beginWindow() {
        this.tickDelta = 0;
        this.observed = false;
    }

    /**
     * 同一足では出来高の差分だけを加算し、足交代時には前足の最終増分も含める。
     * 履歴再読込・出来高逆行・複数足飛びでは区間のティック数を不明とする。
     */
    void observe(const int fromTotal, const int fromPrevious, const datetime fromBar,
            const datetime &fromTimes[], const long &fromVolumes[], const datetime fromProcessed) {
        this.observed = true;
        if (fromTotal <= 0 || fromBar <= 0 || ArraySize(fromTimes) != fromTotal) {
            this.tickDelta = -1;
            this.pendingBars = -1;
            this.lastBar = 0;
            this.lastVolume = -1;
            return;
        }

        if (fromPrevious <= 0 || fromBar != this.lastBar || fromProcessed != this.lastProcessed) {
            this.pendingBars = this.countPending(fromTimes, fromProcessed);
            this.lastProcessed = fromProcessed;
        }

        long volume = -1;
        if (ArraySize(fromVolumes) == fromTotal) {
            int index = fromTotal - 1;
            int step = -1;
            if (ArrayGetAsSeries(fromVolumes)) {
                index = 0;
                step = 1;
            }

            volume = fromVolumes[index];
            if (this.tickDelta >= 0 && fromPrevious > 0 && this.lastVolume >= 0 && volume >= 0) {
                if (fromBar == this.lastBar && volume >= this.lastVolume) {
                    this.tickDelta += volume - this.lastVolume;
                } else if (fromBar > this.lastBar && fromTotal > 1
                        && this.timeAt(fromTimes, 1) == this.lastBar && fromVolumes[index + step] >= this.lastVolume) {
                    this.tickDelta += fromVolumes[index + step] - this.lastVolume + volume;
                } else {
                    this.tickDelta = -1;
                }
            } else {
                this.tickDelta = -1;
            }
        } else {
            this.tickDelta = -1;
        }

        this.lastVolume = volume;
        this.lastBar = fromBar;
    }

    /**
     * 区間内の出来高増分を返す。差分不明時は-1。
     */
    long getTickDelta() {
        return this.tickDelta;
    }

    /**
     * 直近の計算時点で処理済み足より新しい足数。観測・基準足がなければ-1。
     */
    int getPendingBars() {
        if (!this.observed) {
            return -1;
        }

        return this.pendingBars;
    }

private:
    /** 直近の計算で参照した最新足。 */
    datetime lastBar;

    /** 最新足のティック出来高。 */
    long lastVolume;

    /** 未処理足の計算に使った処理済み足。 */
    datetime lastProcessed;

    /** 最新足を含む未処理の足数。 */
    int pendingBars;

    /** 今回の区間に計算イベントがあった場合true。 */
    bool observed;

    /** 区間内のティック出来高増分。 */
    long tickDelta;

    /**
     * 最新足を0として、入力配列の向きに合わせて時刻を取得する。
     */
    datetime timeAt(const datetime &fromTimes[], const int fromShift) {
        if (ArrayGetAsSeries(fromTimes)) {
            return fromTimes[fromShift];
        }

        return fromTimes[ArraySize(fromTimes) - 1 - fromShift];
    }

    /**
     * 休場を本数に含めないよう処理済み足の位置を検索する。履歴に無い場合は推定しない。
     */
    int countPending(const datetime &fromTimes[], const datetime fromProcessed) {
        if (fromProcessed <= 0) {
            return -1;
        }

        if (this.timeAt(fromTimes, 0) == fromProcessed) {
            return 0;
        }

        int left = 1;
        int right = ArraySize(fromTimes) - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            datetime bar = this.timeAt(fromTimes, middle);
            if (bar == fromProcessed) {
                return middle;
            }

            if (bar > fromProcessed) {
                left = middle + 1;
            } else {
                right = middle - 1;
            }
        }

        return -1;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_GAP_ACTIVITY_MQH
