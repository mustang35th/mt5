//+------------------------------------------------------------------+
//|                                       M5ObservationBarTarget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_BAR_TARGET_MQH
#define MSTNG_M5_OBSERVATION_BAR_TARGET_MQH

/**
 * 選択と前後移動に使う足の開始時刻を求める。
 */
class M5ObservationBarTarget {
public:
    /**
     * 上位足表示時だけ代表記録の時刻を時間足の先頭に丸める。
     */
    static datetime targetTime(const ENUM_TIMEFRAMES fromPeriod, const datetime fromTime) {
        if (fromPeriod > PERIOD_M5) {
            int seconds = PeriodSeconds(fromPeriod);

            return fromTime / seconds * seconds;
        }

        return fromTime;
    }
};

#endif // MSTNG_M5_OBSERVATION_BAR_TARGET_MQH
