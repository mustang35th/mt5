//+------------------------------------------------------------------+
//|                          M5ObservationCorrectionMarkerReader.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_M5_OBSERVATION_CORRECTION_MARKER_READER_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_MARKER_READER_MQH

#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 観測の読込区間に対応する補正状態だけを読み、照合した目印へ反映する。
 * 前後パネルの復元は選択時に限定し、未作成・読込失敗時も通常観測を表示する。
 */
class M5ObservationCorrectionMarkerReader {
public:
    /**
     * 時刻昇順の新規取得分または再利用中の表示配列に状態を付加する。過去Runの補完分も元のRunで照合する。
     */
    static void apply(M5ObservationHistoryRecord &fromRecords[], const string fromFile,
            const string fromObservationFile, const bool fromCommon, const string fromMode,
            const string fromSymbol) {
        int count = ArraySize(fromRecords);
        // 既存配列への再照会でも、削除された補正や未作成DBの古い状態を残さない。
        clearStates(fromRecords);
        if (count == 0 || fromFile == "") {
            return;
        }

        uint flags = DATABASE_OPEN_READONLY;
        int folder = 0;
        if (fromCommon) {
            flags |= DATABASE_OPEN_COMMON;
            folder = FILE_COMMON;
        }
        if (!FileIsExist(fromFile, folder)) {
            return;
        }

        int handle = DatabaseOpen(fromFile, flags);
        if (handle == INVALID_HANDLE) {
            return;
        }

        // Run別の既存索引で銘柄・時間足・時刻範囲を絞り、リンクは主キーで参照する。
        int request = DatabasePrepare(handle,
            "SELECT o.bar_time,l.observation_run_id,l.observation_run_uid,l.observation_id,l.snapshot_hash,o.state,o.correction_time_frame "
            "FROM elliot_correction_runs r CROSS JOIN elliot_correction_observations o "
            "CROSS JOIN elliot_correction_observation_links l "
            "WHERE r.source_mode=? AND ((r.schema_version=1 AND r.source_mode='TESTER') OR r.schema_version=2) "
            "AND o.run_id=r.id AND o.symbol_name=? AND o.time_frame=5 AND o.bar_time BETWEEN ? AND ? "
            "AND l.correction_id=o.id AND l.observation_database=? AND l.observation_common=? ORDER BY o.id");
        if (request != INVALID_HANDLE) {
            bool success = DatabaseBind(request, 0, fromMode) && DatabaseBind(request, 1, fromSymbol)
                && DatabaseBind(request, 2, (long)fromRecords[0].barTime)
                && DatabaseBind(request, 3, (long)fromRecords[count - 1].barTime)
                && DatabaseBind(request, 4, fromObservationFile) && DatabaseBind(request, 5, (int)fromCommon)
                && readStates(request, fromRecords);
            DatabaseFinalize(request);
            if (!success) {
                clearStates(fromRecords);
            }
        }
        DatabaseClose(handle);
    }

private:
    /**
     * 通常観測や通貨強弱には触れず、補正マーカーの情報だけを初期化する。
     */
    static void clearStates(M5ObservationHistoryRecord &fromRecords[]) {
        int count = ArraySize(fromRecords);
        for (int i = 0; i < count; i++) {
            fromRecords[i].correctionState = "";
            fromRecords[i].correctionTimeFrame = PERIOD_CURRENT;
        }
    }

    /**
     * 一致する記録が複数ある場合は、詳細読込と同じく最大の補正IDを採用する。
     */
    static bool readStates(const int fromRequest, M5ObservationHistoryRecord &fromRecords[]) {
        while (true) {
            ResetLastError();
            if (!DatabaseRead(fromRequest)) {
                return GetLastError() == ERR_DATABASE_NO_MORE_DATA;
            }

            long barTime = 0;
            long runId = 0;
            long observationId = 0;
            string runUid = "";
            string hash = "";
            string state = "";
            int timeFrame = PERIOD_CURRENT;
            if (!DatabaseColumnLong(fromRequest, 0, barTime) || !DatabaseColumnLong(fromRequest, 1, runId)
                    || !DatabaseColumnText(fromRequest, 2, runUid) || !DatabaseColumnLong(fromRequest, 3, observationId)
                    || !DatabaseColumnText(fromRequest, 4, hash) || !DatabaseColumnText(fromRequest, 5, state)
                    || !DatabaseColumnInteger(fromRequest, 6, timeFrame)) {
                return false;
            }

            int index = findObservation(fromRecords, (datetime)barTime, runId, runUid, observationId, hash);
            if (index >= 0) {
                fromRecords[index].correctionState = state;
                fromRecords[index].correctionTimeFrame = PERIOD_CURRENT;
                if (state == "APPLIED") {
                    fromRecords[index].correctionTimeFrame = timeFrame;
                }
            }
        }
    }

    /**
     * 同じ時刻でも実行・観測・保存内容のいずれかが異なる場合は関連付けない。
     */
    static int findObservation(const M5ObservationHistoryRecord &fromRecords[], const datetime fromTime,
            const long fromRunId, const string fromUid, const long fromId, const string fromHash) {
        int first = M5ObservationRecordSearch::findRecordIndex(fromRecords, fromTime);
        if (first < 0 || !M5ObservationIdentity::hasCorrectionKey(fromRecords[first])
                || !M5ObservationIdentity::matches(fromRecords[first], fromRunId, fromUid, fromId, fromHash)) {
            return -1;
        }

        return first;
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_MARKER_READER_MQH
