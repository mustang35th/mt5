//+------------------------------------------------------------------+
//|                                    M5ObservationRecordSearch.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_SEARCH_MQH
#define MSTNG_M5_OBSERVATION_RECORD_SEARCH_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 時刻昇順の保存M5観測を検索する。未記録枠も表示対象として扱う。
 */
class M5ObservationRecordSearch {
public:
    /**
     * 指定時刻と完全に一致する最初の添字を二分探索する。
     *
     * @return 未選択または一致する足がない場合は-1。
     */
    static int findRecordIndex(const M5ObservationSummary &fromRecords[], const datetime fromTime) {
        if (fromTime <= 0) {
            return -1;
        }

        int first = 0;
        int last = ArraySize(fromRecords);
        int found = -1;
        while (first < last) {
            int middle = first + (last - first) / 2;
            datetime recordTime = fromRecords[middle].barTime;
            if (recordTime < fromTime) {
                first = middle + 1;
            } else {
                if (recordTime == fromTime) {
                    found = middle;
                }

                last = middle;
            }
        }

        return found;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_SEARCH_MQH
