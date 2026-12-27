//+------------------------------------------------------------------+
//|                                ZigZagElliotTimingDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TIMING_DIAGNOSTICS_MQH
#define MSTNG_ZIGZAG_ELLIOT_TIMING_DIAGNOSTICS_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAnalysisAttemptStats.mqh>

/**
 * 更新診断ログの文面、分析試行の集計、60秒の出力間隔を管理する。
 * タイマーの計測値の更新とログ出力自体の計測は呼び出し元が担当する。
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
     * 再初期化時に前回の出力時刻と未出力の試行統計を破棄する。
     */
    void reset() {
        this.recorded = false;
        this.lastLogTick = 0;
        this.attemptStats.reset();
        this.resetTimerWindow();
    }

    /**
     * 各通常タイマーを完了時間で一度だけ分類する。保留件数は対象別に記録する。
     */
    void recordTimerWindow(const double fromMilliseconds, const bool fromSaved, const bool fromAuxiliary) {
        DrawChartActivity::recordTimer(fromMilliseconds);
        if (fromMilliseconds > this.windowMaxMs) {
            this.windowMaxMs = fromMilliseconds;
        }
        if (fromMilliseconds < 50.0) {
            this.under50++;
        } else if (fromMilliseconds < 100.0) {
            this.under100++;
        } else if (fromMilliseconds < 500.0) {
            this.under500++;
        } else if (fromMilliseconds < 1000.0) {
            this.under1000++;
        } else {
            this.atLeast1000++;
        }

        if (fromSaved) {
            this.savedDeferrals++;
        }

        if (fromAuxiliary) {
            this.auxiliaryDeferrals++;
        }
    }

    /**
     * 重複抑制された補完ログも含め、分析の終了時に試行を一度だけ集計する。
     */
    void recordAttempt(const ElliotAnalysisSource fromSource, const ElliotUpdateResult fromResult,
            const ulong fromElapsed) {
        this.attemptStats.recordAttempt(fromSource, fromResult, fromElapsed);
    }

    /**
     * 通常タイマーの初回・60秒経過・単調増加時刻の巻戻りで出力する。
     */
    bool isDue(const ulong fromCurrentTick, const bool fromTimerMode) {
        return fromTimerMode && (!this.recorded || fromCurrentTick < this.lastLogTick
            || fromCurrentTick - this.lastLogTick >= 60000);
    }

    /**
     * 出力期限を迎えた時だけ呼び、タイマーの計測値に今回の区間の試行統計を付加する。
     * タイマーの最大値は維持し、試行統計と時間分布を次の区間に切り替える。
     */
    string takeLog(const ulong fromCurrentTick, UpdateTimingStats &fromStats, const long fromChartId) {
        this.record(fromCurrentTick);

        string window = StringFormat(" timerBuckets=%d,%d,%d,%d,%d deferSaved=%d deferAux=%d windowMaxMs=%.1f",
            this.under50, this.under100, this.under500, this.under1000, this.atLeast1000,
            this.savedDeferrals, this.auxiliaryDeferrals, this.windowMaxMs);
        this.resetTimerWindow();

        return this.build(fromStats) + this.attemptStats.takeAttemptLog(fromChartId) + window;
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
    /** 前回ログからの通常タイマーの最大処理時間。 */
    double windowMaxMs;

    /** 50ms未満の件数。 */
    int under50;

    /** 50ms以上100ms未満の件数。 */
    int under100;

    /** 100ms以上500ms未満の件数。 */
    int under500;

    /** 500ms以上1000ms未満の件数。 */
    int under1000;

    /** 1000ms以上の件数。 */
    int atLeast1000;

    /** 保存観測の保留回数。 */
    int savedDeferrals;

    /** 時間軸と順位帯の保留回数。 */
    int auxiliaryDeferrals;

    /**
     * 通常タイマーの区間統計を初期化する。
     */
    void resetTimerWindow() {
        this.windowMaxMs = 0.0;
        this.under50 = 0;
        this.under100 = 0;
        this.under500 = 0;
        this.under1000 = 0;
        this.atLeast1000 = 0;
        this.savedDeferrals = 0;
        this.auxiliaryDeferrals = 0;
    }

    /** 前回の定期ログ以降に終了した通常分析と補完分析の統計。 */
    ElliotAnalysisAttemptStats attemptStats;

    /** 更新診断を一度でもログへ出力した場合true。 */
    bool recorded;

    /** 最後に出力した単調増加ミリ秒。 */
    ulong lastLogTick;
};

#endif
