//+------------------------------------------------------------------+
//|                                    M5ObservationRedrawPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5OBSERVATION_REDRAW_POLICY_MQH
#define MSTNG_M5OBSERVATION_REDRAW_POLICY_MQH

#include <Mstng\Draw\Observation\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>

/**
 * 読込方針に応じて表示側が実行する処理。配置確認済みの場合だけ表示維持を通知する。
 */
enum ENUM_M5_MARKER_ACTION {
    M5_MARKER_ACTION_NONE,
    M5_MARKER_ACTION_KEEP_VIEW,
    M5_MARKER_ACTION_REDRAW,
    M5_MARKER_ACTION_WAIT_RANGE
};

/**
 * 保存観測を再利用する場合と読込を省略する場合のマーカー再描画条件を管理する。
 * 復元要求があるときは照合を重ねず、次の描画でまとめて復元する。
 */
class M5ObservationRedrawPolicy {
public:
    /**
     * DBを読まない場合の処理を決める。延期中に範囲が変わった場合は旧範囲の復元を避ける。
     */
    static ENUM_M5_MARKER_ACTION resolveWithoutRead(const ENUM_M5_OBSERVATION_READ_ACTION fromAction,
            DrawZigZagElliotM5Observations *fromDrawer, const bool fromRestoreMarkers,
            const bool fromRangeChanged, M5ObservationUpdateTiming &fromTiming) {
        if (fromAction == M5_OBSERVATION_READ_REDRAW) {
            return resolveReuse(fromDrawer, fromRestoreMarkers, fromRangeChanged, true);
        }

        if (fromAction == M5_OBSERVATION_READ_DEFER) {
            if (fromRangeChanged) {
                return M5_MARKER_ACTION_WAIT_RANGE;
            }

            if (fromRestoreMarkers) {
                return M5_MARKER_ACTION_REDRAW;
            }

            return M5_MARKER_ACTION_NONE;
        }

        if (fromAction == M5_OBSERVATION_READ_SKIP
                && needsRepair(fromDrawer, fromRestoreMarkers, fromRangeChanged, fromTiming)) {
            return M5_MARKER_ACTION_REDRAW;
        }

        return M5_MARKER_ACTION_NONE;
    }

    /**
     * 既存の配置を再利用できたとき、チャート変更に対してだけ維持を通知する。
     */
    static ENUM_M5_MARKER_ACTION resolveReuse(DrawZigZagElliotM5Observations *fromDrawer,
            const bool fromRestoreMarkers, const bool fromInvalidated, const bool fromViewChanged) {
        if (!canKeepMarkers(fromDrawer, fromRestoreMarkers, fromInvalidated)) {
            return M5_MARKER_ACTION_REDRAW;
        }

        if (fromViewChanged) {
            return M5_MARKER_ACTION_KEEP_VIEW;
        }

        return M5_MARKER_ACTION_NONE;
    }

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
