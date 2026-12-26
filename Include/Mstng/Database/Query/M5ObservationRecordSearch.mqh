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
    static int findRecordIndex(const M5ObservationSummary &fromRecords[], const datetime fromTime,
            const int fromHint = -1) {
        if (fromTime <= 0) {
            return -1;
        }

        return search(fromRecords, fromTime, fromHint, true);
    }

    /**
     * 指定時刻以降の先頭位置を返す。全件が古い場合は配列の末尾の次を返す。
     */
    static int lowerBound(const M5ObservationSummary &fromRecords[], const datetime fromTime,
            const int fromHint = -1) {
        return search(fromRecords, fromTime, fromHint, false);
    }

private:
    /**
     * 選択時の添字が同時刻の先頭なら再利用する。一覧の入替後は時刻順に探索し直す。
     */
    static int search(const M5ObservationSummary &fromRecords[], const datetime fromTime,
            const int fromHint, const bool fromExactOnly) {
        int first = 0;
        int last = ArraySize(fromRecords);
        if (fromHint >= 0 && fromHint < last && fromRecords[fromHint].barTime == fromTime
                && (fromHint == 0 || fromRecords[fromHint - 1].barTime < fromTime)) {
            return fromHint;
        }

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

        if (fromExactOnly) {
            return found;
        }

        return first;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_SEARCH_MQH
