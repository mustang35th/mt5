//+------------------------------------------------------------------+
//|                                ZigZagElliotTimingDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TIMING_DIAGNOSTICS_MQH
#define MSTNG_ZIGZAG_ELLIOT_TIMING_DIAGNOSTICS_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>

/**
 * 更新診断ログの文面と60秒の出力間隔を管理する。
 * 計測値の更新・ログ出力・出力自体の計測は呼び出し元が担当する。
 */
class ZigZagElliotTimingDiagnostics {
public:
    /**
     * ログ未出力で初期化する。
     */
    ZigZagElliotTimingDiagnostics() {
        this.reset();
    }

    /**
     * 再初期化時に前回の出力時刻を破棄する。
     */
    void reset() {
        this.recorded = false;
        this.lastLogTick = 0;
    }

    /**
     * 通常タイマーの初回・60秒経過・単調増加時刻の巻戻りで出力する。
     */
    bool isDue(const ulong fromCurrentTick, const bool fromTimerMode) {
        return fromTimerMode && (!this.recorded || fromCurrentTick < this.lastLogTick
            || fromCurrentTick - this.lastLogTick >= 60000);
    }

    /**
     * 診断文の組み立て開始前に、今回の出力時刻を記録する。
     */
    void record(const ulong fromCurrentTick) {
        this.recorded = true;
        this.lastLogTick = fromCurrentTick;
    }

    /**
     * 現在の計測値から従来形式のTIMINGログを組み立てる。
     * gapには通常のタイマー待ちとログ出力なども含まれる。
     */
    string build(UpdateTimingStats &fromStats) {
        string mode = "idle";
        if (fromStats.wasTimerAnalysisExecuted()) {
            mode = "analysis";
        }

        string gap = "--";
        if (fromStats.hasTimerGap()) {
            gap = StringFormat("%I64d", (long)fromStats.getTimerGapMilliseconds());
        }

        string attemptInterval = "--";
        string timerDelay = "--";
        if (fromStats.hasAttemptInterval()) {
            attemptInterval = StringFormat("%I64d",
                (long)fromStats.getAttemptIntervalMilliseconds());
            timerDelay = StringFormat("%I64d",
                (long)fromStats.getTimerDelayMilliseconds());
        }

        return StringFormat(
            "TIMING timerMs=%.1f labelsMs=%.1f maxTimerMs=%.1f maxLabelsMs=%.1f gapMs=%s mode=%s attemptIntervalMs=%s timerDelayMs=%s state=%s",
            fromStats.getTimerMilliseconds(),
            fromStats.getTimerLabelMilliseconds(),
            fromStats.getMaximumTimerMilliseconds(),
            fromStats.getMaximumTimerLabelMilliseconds(), gap, mode,
            attemptInterval, timerDelay,
            fromStats.getLastState());
    }

private:
    /** 更新診断を一度でもログへ出力した場合true。 */
    bool recorded;

    /** 最後に出力した単調増加ミリ秒。 */
    ulong lastLogTick;
};

#endif
