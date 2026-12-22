//+------------------------------------------------------------------+
//|                                    M5ObservationRedrawPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5OBSERVATION_REDRAW_POLICY_MQH
#define MSTNG_M5OBSERVATION_REDRAW_POLICY_MQH

#include <Mstng\Draw\Observation\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>

/**
 * 保存観測を再利用する場合と読込を省略する場合のマーカー再描画条件を管理する。
 * 復元要求があるときは照合を重ねず、次の描画でまとめて復元する。
 */
class M5ObservationRedrawPolicy {
public:
    /**
     * 既存配置を維持できるか確認する。選択・ホバー・座標・欠落の照合は描画側が担当する。
     * @param fromInvalidated 表示範囲が変化したか、保存補正を照合した場合true。
     */
    static bool canKeepMarkers(DrawZigZagElliotM5Observations *fromDrawer,
            const bool fromRestoreMarkers, const bool fromInvalidated) {
        return !fromRestoreMarkers && !fromInvalidated && fromDrawer.canKeepMarkers();
    }

    /**
     * 読込を省略する場合、表示範囲が同じときだけ消失を巡回確認する。
     */
    static bool needsRepair(DrawZigZagElliotM5Observations *fromDrawer,
            const bool fromRestoreMarkers, const bool fromRangeChanged, M5ObservationUpdateTiming &fromTiming) {
        if (fromRestoreMarkers) {
            return true;
        }

        if (fromRangeChanged) {
            return false;
        }

        fromTiming.enter(observationMarkerCheck, GetMicrosecondCount());
        bool missing = fromDrawer.checkMarkerObjects();
        fromTiming.enter(observationPrepare, GetMicrosecondCount());

        return missing;
    }
};

#endif // MSTNG_M5OBSERVATION_REDRAW_POLICY_MQH
