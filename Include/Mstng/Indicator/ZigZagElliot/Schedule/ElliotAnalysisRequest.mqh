//+------------------------------------------------------------------+
//|                                        ElliotAnalysisRequest.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_REQUEST_MQH
#define MSTNG_ELLIOT_ANALYSIS_REQUEST_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 通常タイマー、未処理足の優先分析、OnCalculate補完の1回分の実行条件。
 * 予定時刻と再試行状態は呼び出し元の共通スケジュールだけで管理する。
 */
struct ElliotAnalysisRequest {
    /** 分析の実行元。 */
    ElliotAnalysisSource source;

    /** 画面変更時の波動再描画を今回の分析に任せる場合true。 */
    bool deferredWaves;

    /** 同じOnCalculate内で価格履歴の準備を確認済みの場合true。 */
    bool analysisDataReady;

    /** 補完の診断に使う前回タイマーからの経過ミリ秒。 */
    ulong gap;

    /** M1判定期限に間に合わせるため初回分析を前倒しする場合true。 */
    bool advanceM1;

    /**
     * 通常タイマーの実行条件を設定する。
     */
    void prepareTimer(const ulong fromEntryTick, const ulong fromAuxiliaryMicroseconds,
            const bool fromDeferredWaves) {
        this.source = analysisTimer;
        this.entryTick = fromEntryTick;
        this.auxiliaryMicroseconds = fromAuxiliaryMicroseconds;
        this.deferredWaves = fromDeferredWaves;
        this.analysisDataReady = false;
        this.gap = 0;
        this.advanceM1 = false;
    }

    /**
     * 予定に達した未処理足だけを優先する。失敗時に復元できる場合に限り画面変更の描画を保留する。
     */
    bool preparePriority(const ulong fromEntryTick, const bool fromChartChange, const MarketContext &fromMarket,
            ElliotAnalysisSchedule &fromSchedule, ElliotBarProcessingState &fromBars,
            ElliotAnalysisController *fromAnalysis) {
        fromSchedule.prepare(fromMarket.timeFrame);
        if (!fromSchedule.isDue(fromEntryTick)
                || iTime(fromMarket.symbolName, fromMarket.timeFrame, 0) <= fromBars.getLastProcessedTime()) {
            return false;
        }

        bool hold = fromChartChange && fromAnalysis != NULL && fromAnalysis.canHoldChartResult();
        this.prepareTimer(fromEntryTick, 0, hold);

        return true;
    }

    /**
     * タイマー途絶時またはM1の判定期限が迫った初回だけ補完を準備する。
     * 処理済み足ではM1の初回検出や時刻取得を行わない。
     */
    bool prepareFallback(const datetime fromBarTime, const bool fromAnalysisDataReady,
            const ENUM_TIMEFRAMES fromTimeFrame, ElliotBarProcessingState &fromBars,
            ElliotAnalysisSchedule &fromSchedule, UpdateTimingStats &fromStats) {
        if (fromBarTime <= fromBars.getLastProcessedTime()) {
            return false;
        }

        this.source = analysisCalculateFallback;
        this.entryTick = GetTickCount64();
        this.auxiliaryMicroseconds = 0;
        this.deferredWaves = false;
        this.analysisDataReady = fromAnalysisDataReady;
        this.gap = fromStats.getElapsedSinceTimer(this.entryTick);

        return ElliotTimerAnalysis::shouldCalculateFallback(fromBarTime, this.entryTick, this.gap,
            fromTimeFrame, fromSchedule, this.advanceM1);
    }

    /**
     * 描画保留またはM1前倒しの場合だけ通常の期限を待たずに試行する。
     */
    bool beginIfDue(ElliotAnalysisSchedule &fromSchedule, UpdateTimingStats &fromStats,
            const ENUM_TIMEFRAMES fromTimeFrame) {
        return ElliotTimerAnalysis::beginIfDue(fromSchedule, fromStats, fromTimeFrame,
            this.entryTick, this.auxiliaryMicroseconds, this.deferredWaves || this.advanceM1);
    }

    /**
     * 画面変更に伴う描画と競合しない場合だけ、遅延復帰用の描画を使う。
     */
    bool needsRecovery(ElliotChartRedrawSchedule &fromRedraw, UpdateTimingStats &fromStats) {
        return !this.deferredWaves && !fromRedraw.isPending()
            && fromStats.getElapsedSinceTimer(this.entryTick) >= (ulong)ZZE_CALCULATE_FALLBACK_MS;
    }

private:
    /** スケジュールの試行間隔と遅延の基準時刻。 */
    ulong entryTick;

    /** 通常タイマーで先に実行した補助表示の処理時間。 */
    ulong auxiliaryMicroseconds;
};

#endif // MSTNG_ELLIOT_ANALYSIS_REQUEST_MQH
