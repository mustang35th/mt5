//+------------------------------------------------------------------+
//|                                   M5ObservationRecordUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH
#define MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH

#include <Mstng\Database\Query\M5ObservationReuseRange.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordCounts.mqh>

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
     * @return 表示枠の確保・旧配列の退避の失敗、または更新完了。
     */
    static ENUM_M5_OBSERVATION_UPDATE_RESULT update(M5ObservationHistoryRecord &fromRecords[],
            const datetime &fromTimes[], const M5ObservationHistoryRecord &fromSaved[],
            const datetime fromReadStart, const datetime fromStart, const long fromRunId, const bool fromUpdateInPlace,
            M5ObservationRecordCounts &fromCounts, const M5ObservationReuseRange &fromRange) {
        int count = ArraySize(fromTimes);
        M5ObservationHistoryRecord previous[];
        int updateStartIndex = 0;
        if (fromUpdateInPlace) {
            updateStartIndex = findRecordStartIndex(fromTimes, fromReadStart);
        } else {
            bool retainPrevious = fromReadStart > fromStart || fromRange.isAvailable();
            ENUM_M5_OBSERVATION_UPDATE_RESULT result = prepareRecords(fromRecords, previous, count, retainPrevious);
            if (result != M5_OBSERVATION_UPDATE_OK) {
                return result;
            }

            // 既存件数の初期化は両方の配列の準備が成功した後に限る。
            fromCounts.reset();
        }

        int savedIndex = 0;
        int previousIndex = 0;
        for (int i = updateStartIndex; i < count; i++) {
            if (fromUpdateInPlace) {
                fromCounts.remove(fromRecords[i]);
            }

            // 保存値を優先し、再利用できる時刻だけ前回配列を照合する。
            datetime barTime = fromTimes[i];
            if (seekRecordAtTime(fromSaved, savedIndex, barTime)) {
                fromRecords[i] = fromSaved[savedIndex];
            } else if ((barTime < fromReadStart || fromRange.contains(barTime))
                    && seekRecordAtTime(previous, previousIndex, barTime)) {
                fromRecords[i] = previous[previousIndex];
            } else {
                // 欠測時だけ古い波動・通貨強弱を消し、未記録の枠に戻す。
                fromRecords[i].clear();
                fromRecords[i].barTime = barTime;
                fromRecords[i].runId = fromRunId;
            }

            fromCounts.add(fromRecords[i]);
        }

        return M5_OBSERVATION_UPDATE_OK;
    }

    /**
     * 重複区間の表示足がすべて前回配列にあるか確認する。履歴補完で足が増えた場合は再取得する。
     */
    static bool coversRange(const M5ObservationHistoryRecord &fromRecords[], const datetime &fromTimes[],
            const M5ObservationReuseRange &fromRange) {
        int first = findRecordStartIndex(fromTimes, fromRange.startTime);
        int previous = 0;
        for (int i = first; i < ArraySize(fromTimes) && fromRange.contains(fromTimes[i]); i++) {
            if (!seekRecordAtTime(fromRecords, previous, fromTimes[i])) {
                return false;
            }
        }

        return first < ArraySize(fromTimes) && fromRange.contains(fromTimes[first]);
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

private:
    /**
     * 既存値を引き継ぐ場合は新しい表示枠を先に確保し、配列交換で旧表示を退避する。
     * 確保または交換が失敗した場合は、元の表示配列を維持する。
     */
    static ENUM_M5_OBSERVATION_UPDATE_RESULT prepareRecords(M5ObservationHistoryRecord &fromRecords[],
            M5ObservationHistoryRecord &fromPrevious[], const int fromCount, const bool fromRetainPrevious) {
        if (fromRetainPrevious) {
            if (ArrayResize(fromPrevious, fromCount) != fromCount) {
                return M5_OBSERVATION_UPDATE_RECORDS_FAILED;
            }

            if (!ArraySwap(fromRecords, fromPrevious)) {
                return M5_OBSERVATION_UPDATE_PREVIOUS_FAILED;
            }

            return M5_OBSERVATION_UPDATE_OK;
        }

        if (ArrayResize(fromRecords, fromCount) != fromCount) {
            return M5_OBSERVATION_UPDATE_RECORDS_FAILED;
        }

        return M5_OBSERVATION_UPDATE_OK;
    }

    /**
     * 昇順の表示時刻に合わせて、照合位置を対象時刻以降の最初の観測まで進める。
     * @return 対象時刻と一致する観測がある場合true。
     */
    static bool seekRecordAtTime(const M5ObservationHistoryRecord &fromSource[], int &fromIndex,
            const datetime fromBarTime) {
        int count = ArraySize(fromSource);
        while (fromIndex < count && fromSource[fromIndex].barTime < fromBarTime) {
            fromIndex++;
        }

        return fromIndex < count && fromSource[fromIndex].barTime == fromBarTime;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_UPDATER_MQH
