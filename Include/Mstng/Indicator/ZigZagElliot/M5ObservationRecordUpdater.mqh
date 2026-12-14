//+------------------------------------------------------------------+
//|                                   M5ObservationRecordUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH
#define MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 表示配列の更新結果。従来の準備待ち理由と範囲再取得の違いを保持する。
 */
enum ENUM_M5_OBSERVATION_UPDATE_RESULT {
    M5_OBSERVATION_UPDATE_OK = 0,
    M5_OBSERVATION_UPDATE_PREVIOUS_FAILED = 1,
    M5_OBSERVATION_UPDATE_RECORDS_FAILED = 2
};

/**
 * 取得観測を表示時刻へ統合し、未記録枠と保存件数を更新する。
 * DB読込や描画は行わず、差分より前の配列を再利用する。
 */
class M5ObservationRecordUpdater {
public:
    /**
     * 保存値・既存値を表示時刻へ対応付け、置換範囲の件数だけを更新する。
     * @param fromUpdateInPlace 同一時刻配列の差分区間だけを更新する場合true。
     * @return 領域確保の失敗箇所、または更新完了。
     */
    static ENUM_M5_OBSERVATION_UPDATE_RESULT update(M5ObservationHistoryRecord &fromRecords[],
            const datetime &fromTimes[], const M5ObservationHistoryRecord &fromSaved[],
            const datetime fromReadStart, const datetime fromStart, const long fromRunId, const bool fromUpdateInPlace,
            int &fromMatched, int &fromSupplemented, const datetime fromReuseStart = 0,
            const datetime fromReuseEnd = 0) {
        int count = ArraySize(fromTimes);
        M5ObservationHistoryRecord previous[];
        if (!fromUpdateInPlace && (fromReadStart > fromStart || fromReuseStart < fromReuseEnd)) {
            int previousCount = ArraySize(fromRecords);
            if (ArrayResize(previous, previousCount) != previousCount) {
                return M5_OBSERVATION_UPDATE_PREVIOUS_FAILED;
            }

            for (int i = 0; i < previousCount; i++) {
                previous[i] = fromRecords[i];
            }
        }

        if (!fromUpdateInPlace && ArrayResize(fromRecords, count) != count) {
            return M5_OBSERVATION_UPDATE_RECORDS_FAILED;
        }

        int savedIndex = 0;
        int previousIndex = 0;
        int matched = 0;
        int supplemented = 0;
        int updateStartIndex = 0;
        if (fromUpdateInPlace) {
            matched = fromMatched;
            supplemented = fromSupplemented;
            updateStartIndex = findRecordStartIndex(fromTimes, fromReadStart);
        }

        for (int i = updateStartIndex; i < count; i++) {
            if (fromUpdateInPlace && fromRecords[i].id > 0) {
                matched--;
                if (fromRecords[i].isPreviousRun) {
                    supplemented--;
                }
            }

            fromRecords[i].clear();
            fromRecords[i].barTime = fromTimes[i];
            fromRecords[i].runId = fromRunId;
            while (previousIndex < ArraySize(previous) && previous[previousIndex].barTime < fromTimes[i]) {
                previousIndex++;
            }

            bool retained = fromTimes[i] < fromReadStart
                || (fromTimes[i] >= fromReuseStart && fromTimes[i] < fromReuseEnd);
            if (retained && previousIndex < ArraySize(previous) && previous[previousIndex].barTime == fromTimes[i]) {
                fromRecords[i] = previous[previousIndex];
            }

            while (savedIndex < ArraySize(fromSaved) && fromSaved[savedIndex].barTime < fromTimes[i]) {
                savedIndex++;
            }

            if (savedIndex < ArraySize(fromSaved) && fromSaved[savedIndex].barTime == fromTimes[i]) {
                fromRecords[i] = fromSaved[savedIndex];
            }
            if (fromRecords[i].id > 0) {
                matched++;
                if (fromRecords[i].isPreviousRun) {
                    supplemented++;
                }
            }
        }

        fromMatched = matched;
        fromSupplemented = supplemented;

        return M5_OBSERVATION_UPDATE_OK;
    }

    /**
     * 重複区間の表示足がすべて前回配列にあるか確認する。履歴補完で足が増えた場合は再取得する。
     */
    static bool coversRange(const M5ObservationHistoryRecord &fromRecords[], const datetime &fromTimes[],
            const datetime fromStart, const datetime fromEnd) {
        int first = findRecordStartIndex(fromTimes, fromStart);
        int previous = 0;
        for (int i = first; i < ArraySize(fromTimes) && fromTimes[i] < fromEnd; i++) {
            while (previous < ArraySize(fromRecords) && fromRecords[previous].barTime < fromTimes[i]) {
                previous++;
            }

            if (previous >= ArraySize(fromRecords) || fromRecords[previous].barTime != fromTimes[i]) {
                return false;
            }
        }

        return first < ArraySize(fromTimes) && fromTimes[first] < fromEnd;
    }

    /**
     * 表示時刻が全件一致する場合だけ、既存配列の同じ位置を更新できる。
     * 件数・両端が同じでも履歴補完で途中の足が変わった場合は再構築する。
     */
    static bool hasSameRecordTimes(const M5ObservationHistoryRecord &fromRecords[], const datetime &fromTimes[]) {
        int count = ArraySize(fromTimes);
        if (count != ArraySize(fromRecords)) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            if (fromRecords[i].barTime != fromTimes[i]) {
                return false;
            }
        }

        return true;
    }

    /**
     * 時刻昇順の表示足から、差分開始時刻以上の最初の添字を求める。
     * 対象がなければ配列件数を返す。
     */
    static int findRecordStartIndex(const datetime &fromTimes[], const datetime fromStart) {
        int leftIndex = 0;
        int rightIndex = ArraySize(fromTimes);
        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (fromTimes[middleIndex] < fromStart) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH
