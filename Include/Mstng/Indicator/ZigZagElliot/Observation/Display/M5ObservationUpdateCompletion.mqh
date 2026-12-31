//+------------------------------------------------------------------+
//|                                M5ObservationUpdateCompletion.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_UPDATE_COMPLETION_MQH
#define MSTNG_M5_OBSERVATION_UPDATE_COMPLETION_MQH

#include <Mstng\Draw\Observation\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRead.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>

/**
 * 読込済みの観測配列に補正を反映し、差分読込の基準を確定する。
 * 描画先は更新時だけ借り、接続・配列・読込状態は読込元と共用する。
 */
class M5ObservationUpdateCompletion : public M5ObservationDisplayRead {
protected:
    /**
     * 表示配列の補正を確認し、保存パネルを更新する。既存配列の再利用時は読込位置を進めない。
     */
    void completeObservationUpdate(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const bool fromUpdateInPlace, DrawZigZagElliotM5Observations *fromDrawer) {
        // 年またぎの一覧では各年の読込時にその年の補正DBと照合済み。
        if (!this.mixedYears) {
            M5ObservationCorrectionUpdater::applyToDisplayIfDue(fromSource, fromRefresh, this.readState,
                this.correctionSummaries, this.records, this.updateTiming);
        }

        if (fromRefresh.reused) {
            return;
        }

        this.readState.acceptSnapshot(fromRefresh.selectedRunId, fromRefresh.dataVersion, fromRefresh.maxId,
            fromRefresh.readStartTime, fromRefresh.startTime, fromRefresh.nowTick, fromRefresh.reuseRange.isAvailable());

        datetime changedStart = M5ObservationRefreshPolicy::resolveChangedStart(fromRefresh, fromUpdateInPlace);
        fromDrawer.invalidateSavedPanel(changedStart, fromRefresh.endTime);
        this.status = M5ObservationDisplayStatus::build(this.sourceMode, this.readState.getResolvedRunId(),
            this.recordCounts.getMatched(), this.recordCounts.getSupplemented(), this.marketContext.timeFrame,
            fromRefresh.limited);
    }
};

#endif // MSTNG_M5_OBSERVATION_UPDATE_COMPLETION_MQH
