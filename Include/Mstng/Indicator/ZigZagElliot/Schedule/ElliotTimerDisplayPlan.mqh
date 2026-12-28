//+------------------------------------------------------------------+
//|                                       ElliotTimerDisplayPlan.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIMER_DISPLAY_PLAN_MQH
#define MSTNG_ELLIOT_TIMER_DISPLAY_PLAN_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisRequest.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotTimerMeasurement.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常タイマー1回分の表示判断を保持する。次回への保留状態はElliotDisplayDeferralStateで管理する。
 * 保存表示・補助表示・アラートの直前で、それぞれの時点までの経過時間を使う。
 */
struct ElliotTimerDisplayPlan {
    /** 保存観測を次回に回す場合true。 */
    bool deferSaved;

    /** 保存アラートと観測の表示順復元をまとめる場合true。 */
    bool combineSaved;

    /** 画面変更の波動描画を同じ回の分析に任せた場合true。 */
    bool deferredWaves;

    /** 時間軸・順位帯などを次回に回す場合true。 */
    bool deferAuxiliary;

    /** 優先分析で波動の描画または復旧を処理済みか。 */
    bool wavesHandled;

    /**
     * 優先分析がない場合も含め、通常分析と画面変更での二重処理を防ぐ。
     */
    void resolvePriority(ElliotTimerMeasurement &fromMeasurement,
            const ElliotScheduledAnalysisResult fromResult, const bool fromDeferredWaves) {
        this.recordAnalysisResult(fromMeasurement, fromResult);
        this.wavesHandled = fromResult == scheduledAnalysisDrawn
            || (fromDeferredWaves && fromMeasurement.analysisAttempted);
    }

    /**
     * 優先・通常分析ともに、分析失敗は試行済みとして扱い、同じ回の保存アラート読込を抑える。
     */
    void recordAnalysisResult(ElliotTimerMeasurement &fromMeasurement, const ElliotScheduledAnalysisResult fromResult) {
        fromMeasurement.analysisAttempted = fromResult != scheduledAnalysisSkipped;
    }

    /**
     * 未処理足をまだ試行していない場合だけ通常タイマーの分析要求を作る。
     */
    bool prepareRegularAnalysis(ElliotTimerMeasurement &fromMeasurement,
            const ulong fromAuxiliaryMicroseconds, ElliotAnalysisRequest &fromRequest) {
        if (fromMeasurement.analysisAttempted) {
            return false;
        }

        fromRequest.prepareTimer(fromMeasurement.entryTick, fromAuxiliaryMicroseconds, this.deferredWaves);

        return true;
    }

    /**
     * 新規足の優先判定後に、保存観測の処理と待機中の表示更新を決める。
     */
    void prepare(ElliotTimerMeasurement &fromMeasurement, const bool fromChartChange,
            UpdateTimingStats &fromStats, ElliotChartRedrawSchedule &fromSchedule,
            ZigZagElliotSavedDisplays &fromSaved, const bool fromRegularDue = false) {
        this.deferredWaves = false;
        this.chartChange = fromChartChange;
        this.delayed = fromStats.getElapsedSinceTimer(fromMeasurement.entryTick) >= (ulong)ZZE_CALCULATE_FALLBACK_MS;
        this.mustResumeSaved = fromSchedule.hasDeferredSaved();
        bool slowRead = this.hasSlowRead(fromMeasurement, fromSchedule);
        this.deferSaved = fromSchedule.deferSavedDisplay(this.chartChange, this.delayed || slowRead || fromMeasurement.isSlow());
        fromMeasurement.deferIdle = this.delayed && this.deferSaved;
        this.resumeSaved = fromSchedule.resumeSavedFirst(this.delayed, this.chartChange) && fromSaved.hasObservations();
        // 定期分析の復元要求も保存観測の更新に合流させる。分析の実行可否は従来の時刻で判定する。
        this.combineSaved = !this.deferSaved && !this.chartChange && !fromMeasurement.analysisAttempted
            && !fromSchedule.isPending() && fromSaved.hasObservations()
            && (fromSaved.hasPendingAlerts() || (fromRegularDue && !Util::isStrategyTester()));
    }

    /**
     * 定期分析やアラートとまとめず、分析前に保存表示を更新する場合true。
     */
    bool shouldDrawSavedFirst() {
        return !this.combineSaved && !this.deferSaved;
    }

    /**
     * 保存表示に要した時間を含めて判断する。優先復帰中は通常の保留状態を進めない。
     */
    void resolveAuxiliary(ElliotTimerMeasurement &fromMeasurement, ElliotChartRedrawSchedule &fromSchedule) {
        bool slowRead = this.hasSlowRead(fromMeasurement, fromSchedule);
        // 分析の担当秒から時間軸・順位帯の定期更新を外す。操作中と保存表示の復帰時は従来の順序を守る。
        bool analysisSlot = !this.chartChange && !fromSchedule.isPending() && !this.mustResumeSaved
            && DrawSyncPolicy::isLiveAnalysisSlot(fromMeasurement.entryTick);
        this.deferAuxiliary = this.resumeSaved || fromSchedule.deferAuxiliary(
            this.delayed || slowRead || analysisSlot || DrawSyncTiming::waitReached(50000)
            || fromMeasurement.hasElapsed(ZZE_AUXILIARY_BUDGET_MS));
        if (slowRead && this.deferAuxiliary && !this.resumeSaved) {
            DrawSyncTiming::recordSyncDeferral();
        }
    }

    /**
     * 分析を試みなかった回だけ、補助表示までの同期遅延を含めて保存アラートの読込負荷を確認する。
     */
    bool isAlertBusy(ElliotTimerMeasurement &fromMeasurement, ElliotChartRedrawSchedule &fromSchedule) {
        return this.delayed || this.resumeSaved || this.chartChange || fromSchedule.isPending()
            || fromMeasurement.isSlow() || this.hasSlowRead(fromMeasurement, fromSchedule);
    }

    /**
     * 分析・保存表示の終了時に待機描画を判断し、ステータスの補助更新を省くか返す。
     */
    bool resolveIdle(ElliotTimerMeasurement &fromMeasurement, ElliotChartRedrawSchedule &fromSchedule) {
        bool slowIdle = !fromMeasurement.analysisAttempted && this.hasSlowRead(fromMeasurement, fromSchedule);
        fromMeasurement.deferIdle = fromSchedule.deferIdleDisplay(this.chartChange,
            fromMeasurement.deferIdle || slowIdle || DrawSyncTiming::waitReached(100000)
                || fromMeasurement.hasElapsed(ZZE_IDLE_BUDGET_MS));

        return fromMeasurement.analysisAttempted || fromMeasurement.deferIdle;
    }

    /**
     * アラート処理後にも残り時間を確認する。復元要求は描画時まで残し、連続延期はしない。
     */
    bool shouldDrawCombined(ElliotTimerMeasurement &fromMeasurement, ElliotChartRedrawSchedule &fromSchedule) {
        if (!this.combineSaved) {
            return false;
        }

        if (!this.mustResumeSaved && fromMeasurement.isSlow()) {
            this.deferSaved = fromSchedule.deferSavedDisplay(false, true);
        }

        return !this.deferSaved;
    }

private:
    /** 前回の負荷超過で保存観測を保留していたか。 */
    bool mustResumeSaved;

    /** 前回のタイマー終了から遅延している場合true。 */
    bool delayed;

    /** 今回、画面変更の再描画が必要な場合true。 */
    bool chartChange;

    /** 保存観測の表示を補助表示より先に復帰させる場合true。 */
    bool resumeSaved;

    /**
     * 各表示の直前で評価し、同じタイマーの途中で発生した同期遅延も検出する。
     */
    bool hasSlowRead(ElliotTimerMeasurement &fromMeasurement, ElliotChartRedrawSchedule &fromSchedule) {
        return !this.chartChange && !fromSchedule.isPending()
            && DrawSyncTiming::hasSlowReadSince(fromMeasurement.startMicroseconds);
    }
};

#endif // MSTNG_ELLIOT_TIMER_DISPLAY_PLAN_MQH
