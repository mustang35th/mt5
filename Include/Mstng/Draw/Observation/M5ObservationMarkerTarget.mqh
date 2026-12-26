//+------------------------------------------------------------------+
//|                                    M5ObservationMarkerTarget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH
#define MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH

#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>

/**
 * M5は全観測、上位足は各足の代表記録を対象とし、表示する足の開始時刻を求める。
 */
class M5ObservationMarkerTarget {
public:
    /**
     * 対象足に応じた表示件数を返す。
     */
    static int countTargets(const ENUM_TIMEFRAMES fromPeriod, const int fromCount,
            H1ObservationRepresentativeCache &fromHours) {
        if (fromPeriod > PERIOD_M5) {
            return fromHours.getCount();
        }

        return fromCount;
    }

    /**
     * 描画順を保存観測配列の添字に変換する。
     */
    static int targetIndex(const ENUM_TIMEFRAMES fromPeriod, const int fromIndex,
            H1ObservationRepresentativeCache &fromHours) {
        if (fromPeriod > PERIOD_M5) {
            return fromHours.getRecordIndex(fromIndex);
        }

        return fromIndex;
    }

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

    /**
     * 観測から対象足の価格取得範囲を求める。対象がなければ両端を0にする。
     * @return 昇順配列の両端をそのまま使え、直前の価格照合結果を引き継げる場合true。
     */
    static bool resolveRateRange(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            datetime &fromStartTime, datetime &fromEndTime) {
        int count = ArraySize(fromRecords);
        if (count > 0) {
            fromStartTime = targetTime(fromPeriod, fromRecords[0].barTime);
            fromEndTime = targetTime(fromPeriod, fromRecords[count - 1].barTime);
            if (fromStartTime > 0 && fromEndTime >= fromStartTime) {
                return true;
            }
        }

        // 端点が未確定または逆順なら、有効な観測だけで範囲を求め直す。
        fromStartTime = 0;
        fromEndTime = 0;
        for (int i = 0; i < count; i++) {
            if (fromRecords[i].barTime <= 0) {
                continue;
            }

            datetime markerTime = targetTime(fromPeriod, fromRecords[i].barTime);
            if (fromStartTime == 0 || markerTime < fromStartTime) {
                fromStartTime = markerTime;
            }
            if (markerTime > fromEndTime) {
                fromEndTime = markerTime;
            }
        }

        return false;
    }
};

#endif // MSTNG_M5_OBSERVATION_MARKER_TARGET_MQH
