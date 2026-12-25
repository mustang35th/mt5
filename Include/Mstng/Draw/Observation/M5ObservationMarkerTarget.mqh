//+------------------------------------------------------------------+
//|                                    M5ObservationMarkerTarget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH
#define MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH

#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>

/**
 * M5は全観測、H1は各時間の代表記録を対象とし、表示する足の開始時刻を求める。
 */
class M5ObservationMarkerTarget {
public:
    /**
     * 対象足に応じた表示件数を返す。
     */
    static int countTargets(const ENUM_TIMEFRAMES fromPeriod, const int fromCount,
            H1ObservationRepresentativeCache &fromHours) {
        if (fromPeriod == PERIOD_H1) {
            return fromHours.getCount();
        }

        return fromCount;
    }

    /**
     * 描画順を保存観測配列の添字に変換する。
     */
    static int targetIndex(const ENUM_TIMEFRAMES fromPeriod, const int fromIndex,
            H1ObservationRepresentativeCache &fromHours) {
        if (fromPeriod == PERIOD_H1) {
            return fromHours.getRecordIndex(fromIndex);
        }

        return fromIndex;
    }

    /**
     * H1表示時だけ代表記録の時刻を時間足の先頭に丸める。
     */
    static datetime targetTime(const ENUM_TIMEFRAMES fromPeriod, const datetime fromTime) {
        if (fromPeriod == PERIOD_H1) {
            return fromTime / 3600 * 3600;
        }

        return fromTime;
    }
};

#endif // MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH
