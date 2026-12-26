//+------------------------------------------------------------------+
//|                                      AuxiliaryUpdateSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_AUXILIARY_UPDATE_SCHEDULE_MQH
#define MSTNG_AUXILIARY_UPDATE_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>

/**
 * 補助表示だけの定期更新を、チャートと処理種別に応じた固定時刻へ分散する。
 * 分析・アラートのタイマーには使用しない。
 */
class AuxiliaryUpdateSchedule {
public:
    /**
     * 前回処理以降にチャート固有の更新枠を通過した場合true。
     * 遅延しても追いつき実行を連発せず、利用側は実際の実行時刻を保存する。
     *
     * @param fromTaskIndex 保存観測=1、順位帯=2、日本時間軸=3。
     * @param fromTester テスターでは従来の経過時間による判定を維持する。
     */
    static bool isDue(const ulong fromNowTick, const ulong fromLastTick,
            const ulong fromInterval, const long fromChartId, const int fromTaskIndex,
            const bool fromTester) {
        // 隣接するChartIDも離れた枠へ割り当てる。
        ulong phase = 0;
        if (!fromTester && fromInterval > 0) {
            ulong mixed = (((ulong)fromChartId % 1000003) * 7919
                + (ulong)fromTaskIndex * 104729) % 1000003;
            phase = (mixed + DrawSyncPolicy::getDisplayShift()) % fromInterval;
        }

        return isPhaseDue(fromNowTick, fromLastTick, fromInterval, phase, fromTester);
    }

    /**
     * 事前に決めた周期内の更新時刻を通過したか、単調時計で判定する。
     * @param fromPhase 周期の先頭から更新時刻までのミリ秒数（周期未満）。
     */
    static bool isPhaseDue(const ulong fromNowTick, const ulong fromLastTick,
            const ulong fromInterval, const ulong fromPhase, const bool fromTester) {
        if (fromInterval == 0) {
            return false;
        }

        if (fromLastTick == 0 || fromNowTick < fromLastTick) {
            return true;
        }

        if (fromTester) {
            return fromNowTick - fromLastTick >= fromInterval;
        }

        ulong remainder = fromLastTick % fromInterval;
        ulong waitMilliseconds = fromInterval - remainder + fromPhase;
        if (remainder < fromPhase) {
            waitMilliseconds = fromPhase - remainder;
        }

        return fromNowTick - fromLastTick >= waitMilliseconds;
    }
};

#endif
