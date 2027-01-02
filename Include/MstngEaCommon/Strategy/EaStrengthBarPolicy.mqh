//+------------------------------------------------------------------+
//|                                          EaStrengthBarPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_STRENGTH_BAR_POLICY_MQH
#define MSTNG_EA_STRENGTH_BAR_POLICY_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 時間足ごとのエントリー判定に必要なM5順位の時刻と充足条件。
 */
class EaStrengthBarPolicy {
public:
    /**
     * テスターの下位足価格を要求せず、対象足の範囲と順位の実時刻を照合する。
     */
    static bool matchesBar(const ENUM_TIMEFRAMES fromPeriod, const datetime fromBarTime,
            const datetime fromExecutionTime, const CurrencyStrengthExecutionInfo &fromInfo) {
        datetime target = fromBarTime;
        if (fromPeriod == PERIOD_H1 || fromPeriod == PERIOD_M15) {
            target = M5BarInterval::getBarTime(fromExecutionTime);
            if (target < fromBarTime || target >= fromBarTime + PeriodSeconds(fromPeriod)) {
                return false;
            }
        } else if (fromPeriod != PERIOD_M5) {
            return false;
        }

        return ZigZagElliotEntryRanks::hasRanksAt(fromInfo, fromPeriod, target,
            ZigZagElliotEntryRanks::longMediumOnly(fromPeriod));
    }
};

#endif // MSTNG_EA_STRENGTH_BAR_POLICY_MQH
