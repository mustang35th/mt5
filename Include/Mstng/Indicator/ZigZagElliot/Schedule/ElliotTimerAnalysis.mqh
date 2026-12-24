//+------------------------------------------------------------------+
//|                                          ElliotTimerAnalysis.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_TIMER_ANALYSIS_MQH
#define MSTNG_ZZE_ELLIOT_TIMER_ANALYSIS_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDeferredWaveRedraw.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>

/**
 * 予約分析の到達点。タイマーは試行の有無、価格更新は波動描画の有無を参照する。
 */
enum ElliotScheduledAnalysisResult {
    scheduledAnalysisSkipped,
    scheduledAnalysisAttempted,
    scheduledAnalysisDrawn
};

/**
 * タイマー分析の開始判定・計測開始と、分析後の保留波動の確定をまとめる。
 * 分析本体と復帰した波動の再描画は呼び出し元で行う。
 */
class ElliotTimerAnalysis {
public:
    /**
     * タイマーの途絶、または次回分析がM1の判定期限に間に合わない場合に補完する。
     * 初検出の記録だけを進め、分析予約の更新はbeginIfDueに任せる。
     *
     * @param advanceM1 分析間隔を待たずにM1分析を試行する場合true
     */
    static bool shouldCalculateFallback(const datetime fromCurrentBarTime, const ulong fromNow,
            const ulong fromGap, const ENUM_TIMEFRAMES fromTimeFrame,
            ElliotAnalysisSchedule &fromSchedule, bool &advanceM1) {
        advanceM1 = false;
        if (fromTimeFrame == PERIOD_M1 && fromSchedule.observeM1Bar(fromCurrentBarTime)) {
            advanceM1 = ElliotBarDecision::wouldMissM1Deadline(
                fromCurrentBarTime, fromSchedule.getRemainingMilliseconds(fromNow));
        }

        return advanceM1 || fromGap >= (ulong)ZZE_CALCULATE_FALLBACK_MS;
    }

    /**
     * 保留描画とM1の前倒しは必ず試行する。通常は予定時刻まで計測を開始しない。
     *
     * @return 分析を開始する場合true。
     */
    static bool beginIfDue(ElliotAnalysisSchedule &fromSchedule, UpdateTimingStats &fromStats,
            const ENUM_TIMEFRAMES fromTimeFrame, const ulong fromEntryTick,
            const ulong fromAuxiliaryMicroseconds, const bool fromForceAttempt) {
        fromSchedule.prepare(fromTimeFrame);
        if (!fromForceAttempt && !fromSchedule.isDue(GetTickCount64())) {
            return false;
        }

        // 再試行の予約を解除する前に、今回の遅延計測に使う待機秒数を確定する。
        int intervalSeconds = fromSchedule.getIntervalSeconds();
        fromSchedule.recordAttempt(GetTickCount64());
        fromStats.beginAttempt(fromEntryTick, fromSchedule.getLastAttemptTick(),
            intervalSeconds, fromAuxiliaryMicroseconds);

        return true;
    }

    /**
     * 描画成功時だけ分析時刻を更新し、保留中の波動を確定または復帰する。
     *
     * @return 復帰した波動の再描画が必要な場合true。
     */
    static bool finish(ElliotDeferredWaveRedraw &fromRedraw, ZigZagElliotEventTiming &fromTiming,
            const bool fromDrawn) {
        fromRedraw.endRecovery();
        if (fromDrawn) {
            fromTiming.recordAnalysis(TimeLocal());
        }

        return fromRedraw.finish(fromDrawn);
    }

    /**
     * 試行済みの分析を描画の成否で分類する。未実行は開始判定で処理する。
     */
    static ElliotScheduledAnalysisResult attemptedResult(const bool fromDrawn) {
        if (fromDrawn) {
            return scheduledAnalysisDrawn;
        }

        return scheduledAnalysisAttempted;
    }
};

#endif // MSTNG_ZZE_ELLIOT_TIMER_ANALYSIS_MQH
