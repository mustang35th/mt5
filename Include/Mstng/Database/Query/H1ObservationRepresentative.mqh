//+------------------------------------------------------------------+
//|                                  H1ObservationRepresentative.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH
#define MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 上位足表示の補正照合・描画・前後移動で同じM5記録を選択する。
 */
class H1ObservationRepresentative {
public:
    /**
     * 表示足の開始時刻と一致するM5枠だけを選ぶ。
     * 開始枠が未記録でもそのまま残し、途中の観測では補完しない。
     */
    static int hourRepresentativeIndex(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex,
            const int fromSeconds = 3600) {
        if (fromSeconds <= 0 || fromIndex < 0 || fromIndex >= ArraySize(fromRecords)) {
            return -1;
        }

        datetime bar = fromRecords[fromIndex].barTime;
        if (bar <= 0 || bar % fromSeconds != 0) {
            return -1;
        }

        return fromIndex;
    }
};

#endif // MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH
