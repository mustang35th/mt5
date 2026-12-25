//+------------------------------------------------------------------+
//|                                    ZigZagElliotEaCyclePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CYCLE_POLICY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CYCLE_POLICY_MQH

/** M5で1回の巡回に処理できる最大件数。 */
const int zigZagEaM5CycleLimit = 4;

/** M15で1回の巡回に処理できる最大件数。 */
const int zigZagEaM15CycleLimit = 2;

/** 2件目以降の開始前に確認する経過時間の上限。 */
const ulong zigZagEaCycleBudgetUs = 100000;

/**
 * M5・M15の1巡回あたりの件数と次候補を選ぶまでの時間を制限する。
 */
class ZigZagElliotEaCyclePolicy {
public:
    /**
     * 保護を先に済ませた後の分析件数を時間足別に制限する。
     */
    static int cycleLimit(const ENUM_TIMEFRAMES fromPeriod) {
        if (fromPeriod == PERIOD_M5) {
            return zigZagEaM5CycleLimit;
        }

        return zigZagEaM15CycleLimit;
    }

    /**
     * 2件目以降の候補を選ぶ直前に時間上限を確認する。
     */
    static bool canContinueCycle(const ulong fromCycleStart) {
        return GetMicrosecondCount() - fromCycleStart < zigZagEaCycleBudgetUs;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CYCLE_POLICY_MQH
