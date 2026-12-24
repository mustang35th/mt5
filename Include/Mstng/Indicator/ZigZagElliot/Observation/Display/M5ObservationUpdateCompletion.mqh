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
#include <Mstng\Util\Util.mqh>

/**
 * 読込済みの観測配列に補正と通貨強弱を反映し、差分読込の基準を確定する。
 * 描画先は更新時だけ借り、接続・配列・読込状態は読込元と共用する。
 */
class M5ObservationUpdateCompletion : public M5ObservationDisplayRead {
protected:
    /**
     * 表示配列の補正を確認し、保存パネルと通貨強弱を更新する。既存配列の再利用時は読込位置を進めない。
     * @return 補正の再取得または読込失敗によるマーカーの再描画が必要な場合true。
     */
    bool completeObservationUpdate(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const bool fromUpdateInPlace, DrawZigZagElliotM5Observations *fromDrawer) {
        bool correctionRedrawRequired = M5ObservationCorrectionUpdater::applyToDisplayIfDue(fromSource, fromRefresh, this.readState,
            this.correctionMarkers, this.records, this.updateTiming);
        if (fromRefresh.reused) {
            this.applyObservationRange(fromRefresh, false, fromDrawer);

            return correctionRedrawRequired;
        }

        this.readState.acceptSnapshot(fromRefresh.selectedRunId, fromRefresh.dataVersion, fromRefresh.maxId,
            fromRefresh.readStartTime, fromRefresh.startTime, fromRefresh.nowTick, fromRefresh.reuseRange.isAvailable());

        this.applyObservationRange(fromRefresh, fromUpdateInPlace, fromDrawer);
        this.status = M5ObservationDisplayStatus::build(this.sourceMode, this.readState.getResolvedRunId(),
            this.recordCounts.getMatched(), this.recordCounts.getSupplemented(), this.marketContext.timeFrame,
            fromRefresh.limited);

        return correctionRedrawRequired;
    }

private:
    /**
     * 変更された観測に対応するパネルだけを無効化し、通貨強弱に同じ変更範囲を渡す。
     * 観測の再利用時も通貨強弱そのものの更新確認は続ける。
     */
    void applyObservationRange(const M5ObservationRefresh &fromRefresh,
            const bool fromUpdateInPlace, DrawZigZagElliotM5Observations *fromDrawer) {
        datetime changedStart = M5ObservationRefreshPolicy::resolveChangedStart(fromRefresh, fromUpdateInPlace);
        bool forceStrength = false;
        if (!fromRefresh.reused) {
            fromDrawer.invalidateSavedPanel(changedStart, fromRefresh.endTime);
            forceStrength = fromRefresh.rangeInvalidated || Util::isStrategyTester();
        }

        this.updateStrength(fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
            forceStrength, changedStart, fromDrawer);
    }

    /**
     * 通貨強弱の表示範囲と直前M5をまとめて読み、観測時刻へ厳密に対応付ける。
     * 失敗時は古いキャッシュを表示せず、波動とは独立した取得状態を残す。
     */
    void updateStrength(const datetime fromStart, const datetime fromEnd, const datetime fromKnownTime,
            const bool fromForce, const datetime fromRecordsChangedStart, DrawZigZagElliotM5Observations *fromDrawer) {
        this.updateTiming.enter(observationStrength, GetMicrosecondCount());
        this.strengthLoader.update(this.config, this.marketContext.symbolName, this.records,
            fromStart, fromEnd, fromKnownTime, fromForce, fromRecordsChangedStart);
        if (fromDrawer != NULL) {
            fromDrawer.invalidateSavedPanel(this.strengthLoader.getLastAppliedStartTime(), fromEnd);
        }

        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
    }
};

#endif // MSTNG_M5_OBSERVATION_UPDATE_COMPLETION_MQH
