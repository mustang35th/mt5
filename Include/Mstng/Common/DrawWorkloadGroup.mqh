//+------------------------------------------------------------------+
//|                                            DrawWorkloadGroup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_GROUP_MQH
#define MSTNG_DRAW_WORKLOAD_GROUP_MQH

#include <Mstng\Common\DrawSyncStatistics.mqh>

/**
 * 同期取得の内訳。末尾の件数を集計配列と出力名で共有する。
 */
enum ENUM_DRAW_WORKLOAD_GROUP {
    workloadPanelBack,
    workloadPanelRow,
    workloadPanelOther,
    workloadPanelStats,
    workloadRound,
    workloadTimerLabel,
    workloadDay,
    workloadInfo,
    workloadOther,
    workloadGroupCount
};

/**
 * 既存の計測所有者とオブジェクト名から集計区分を決める。
 */
class DrawWorkloadGroup {
public:
    /**
     * 既存の所有者区分を保ったまま内訳の添字を返す。
     */
    static int findGroup(const int fromOwner, const string fromName) {
        if (fromOwner == syncStatistics) {
            return workloadPanelStats;
        }

        if (fromOwner == syncPanel) {
            if (StringFind(fromName, "Row") >= 0) {
                return workloadPanelRow;
            }

            if (StringFind(fromName, "Background") >= 0) {
                return workloadPanelBack;
            }

            return workloadPanelOther;
        }

        if (fromOwner != syncOther) {
            return -1;
        }

        if (StringFind(fromName, "ZigZagElliotRound") >= 0) {
            return workloadRound;
        }

        if (StringFind(fromName, "ProcessingTime") >= 0) {
            return workloadTimerLabel;
        }

        if (StringFind(fromName, "InfoDayRange") >= 0) {
            return workloadDay;
        }

        if (StringFind(fromName, "ZigZagElliotInfo") >= 0) {
            return workloadInfo;
        }

        return workloadOther;
    }
};

#endif // MSTNG_DRAW_WORKLOAD_GROUP_MQH
