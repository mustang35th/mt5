//+------------------------------------------------------------------+
//|                                           AlertDisplayTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_DISPLAY_TIMING_MQH
#define MSTNG_ALERT_DISPLAY_TIMING_MQH

/**
 * 通常チャートの保存アラート更新で、直前の計測点からの時間を加算する区間。
 */
enum AlertDisplayPhase {
    alertDisplayConnection,
    alertDisplayRange,
    alertDisplayQuery,
    alertDisplayMerge,
    alertDisplayEntry,
    alertDisplayLabels,
    alertDisplayNavigation,
    alertDisplayOther,
    alertDisplayPhaseCount
};

/**
 * 保存アラート表示の内訳を計測し、未出力の最大時間と同じ回の内訳だけを保持する。
 * 参照は更新処理の間だけ借用し、DBや描画オブジェクトに保存しない。
 */
class AlertDisplayTiming {
public:
    /**
     * 初回の出力まで保留データのない状態で開始する。
     */
    AlertDisplayTiming() {
        this.reset();
    }
    /**
     * 保留中の内訳を破棄する。
     */
    void reset() {
        this.pending = false;
    }

    /**
     * 今回の計測を開始する。前回までの最大値は出力まで残す。
     */
    void begin() {
        ArrayInitialize(this.elapsed, 0);
        this.started = GetMicrosecondCount();
        this.previous = this.started;
    }

    /**
     * 直前の計測点からの時間を1区間にだけ加える。診断無効時は時計を読まない。
     */
    static void mark(AlertDisplayTiming *fromTiming, const AlertDisplayPhase fromPhase) {
        if (fromTiming == NULL) {
            return;
        }

        ulong now = GetMicrosecondCount();
        fromTiming.elapsed[fromPhase] += now - fromTiming.previous;
        fromTiming.previous = now;
    }

    /**
     * 最後の計測点までの総時間をマイクロ秒で返す。
     */
    ulong total() {
        return this.previous - this.started;
    }

    /**
     * 表示全体の最大値を更新したときだけ同じ回の内訳を保存する。
     */
    void keepPeak() {
        ArrayCopy(this.peak, this.elapsed);
        this.pending = true;
    }

    /**
     * 未出力の最大値に対応する内訳を一度だけ返す。
     */
    string takeLog() {
        if (!this.pending) {
            return "";
        }

        this.pending = false;

        return StringFormat(" AlertDisplayDetail(connectMs=%.1f rangeMs=%.1f queryMs=%.1f mergeMs=%.1f"
            + " entryMs=%.1f labelsMs=%.1f navigationMs=%.1f otherMs=%.1f)",
            (double)this.peak[alertDisplayConnection] / 1000.0, (double)this.peak[alertDisplayRange] / 1000.0,
            (double)this.peak[alertDisplayQuery] / 1000.0, (double)this.peak[alertDisplayMerge] / 1000.0,
            (double)this.peak[alertDisplayEntry] / 1000.0, (double)this.peak[alertDisplayLabels] / 1000.0,
            (double)this.peak[alertDisplayNavigation] / 1000.0, (double)this.peak[alertDisplayOther] / 1000.0);
    }

private:
    /** 表示更新の開始時刻。 */
    ulong started;

    /** 直前の計測点。 */
    ulong previous;

    /** 今回の区間別マイクロ秒。 */
    ulong elapsed[alertDisplayPhaseCount];

    /** 未出力の最大時間に対応する区間別マイクロ秒。 */
    ulong peak[alertDisplayPhaseCount];

    /** 出力待ちの内訳がある場合true。 */
    bool pending;
};

#endif // MSTNG_ALERT_DISPLAY_TIMING_MQH
