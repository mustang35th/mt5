//+------------------------------------------------------------------+
//|                                    M5ObservationRecordReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_READER_MQH
#define MSTNG_M5_OBSERVATION_RECORD_READER_MQH

#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>
#include <Mstng\Database\Query\M5ObservationColumn.mqh>
#include <Mstng\Database\Query\M5ObservationColumnReader.mqh>
#include <Mstng\Database\Query\M5ObservationFrameReader.mqh>
#include <Mstng\Database\Query\M5ObservationRecordBuffer.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 保存M5観測の親行を検証し、同じ観測IDの時間足を一つの記録へ復元する。
 */
class M5ObservationRecordReader {
public:
    /**
     * 親観測の切替時に上限・重複・保存メタデータを検証して7足を格納する。
     */
    static bool appendRow(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationHistoryRecord &fromRecords[], M5ObservationRecordBuffer &fromBuffer,
            string &fromError, const bool fromMarkersOnly) {
        long observationId = 0;
        if (!M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_ID, observationId) || observationId <= 0) {
            fromError = "M5観測IDが不正です。";

            return false;
        }

        int count = fromBuffer.getCount();
        if (count == 0 || fromRecords[count - 1].id != observationId) {
            if (!fromBuffer.reserveNext(fromRecords, fromError)) {
                return false;
            }

            fromRecords[count].clear();
            fromRecords[count].id = observationId;
            if (!M5ObservationRecordReader::readParent(fromRequest, fromRunId, fromKnownTime,
                    fromAnalysisVersion, fromAnalysisHash, fromRecords[count], fromError, fromMarkersOnly)) {
                return false;
            }

            if (count > 0 && fromRecords[count - 1].barTime == fromRecords[count].barTime) {
                fromError = "同じRun・M5時刻の観測が重複しています。";

                return false;
            }

            fromBuffer.accept();
        }

        if (DatabaseColumnType(fromRequest, M5_OBS_COL_FRAME_ID) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return M5ObservationFrameReader::readFrame(fromRequest, fromRecords[fromBuffer.getCount() - 1], fromError, fromMarkersOnly);
    }

private:
    /**
     * 親観測の時刻とRunに対する整合を確認する。
     */
    static bool readParent(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationHistoryRecord &fromRecord, string &fromError, const bool fromMarkersOnly) {
        long anchorTimeFrame = 0;
        long timeFrameCount = 0;
        long metricsCount = 0;
        string capturePhase = "";
        string analysisVersion = "";
        string analysisHash = "";
        if (!M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_RUN_ID, fromRecord.runId)
                || fromRecord.runId <= 0 || fromRecord.runId > fromRunId
                || !M5ObservationColumnReader::readTimeValue(fromRequest, M5_OBS_COL_BAR_TIME, fromRecord.barTime) || fromRecord.barTime <= 0
                || fromRecord.barTime > fromKnownTime
                || !M5ObservationColumnReader::readOptionalTime(fromRequest, M5_OBS_COL_JST_TIME, fromRecord.jstTime)
                || !M5ObservationColumnReader::readOptionalTime(fromRequest, M5_OBS_COL_CAPTURE_TIME, fromRecord.captureTime)
                || fromRecord.captureTime > fromKnownTime
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_ANCHOR_TIME_FRAME, anchorTimeFrame) || anchorTimeFrame != PERIOD_M5
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_CAPTURE_PHASE, capturePhase) || capturePhase != "BAR_OPEN_FIRST_SUCCESS"
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_FRAME_COUNT, timeFrameCount) || timeFrameCount != 7
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_ANALYSIS_VERSION, analysisVersion) || analysisVersion != fromAnalysisVersion
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_ANALYSIS_HASH, analysisHash) || analysisHash != fromAnalysisHash) {
            fromError = "M5観測の保存時刻・Run・分析情報が不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, M5_OBS_COL_METRICS_COUNT) != DATABASE_FIELD_TYPE_NULL
                && (!M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_METRICS_COUNT, metricsCount) || metricsCount < 0 || metricsCount > 1)) {
            fromError = "M5観測の取得品質行が重複または不正です。";

            return false;
        }

        if (fromRecord.captureTime > 0 && fromRecord.captureTime < fromRecord.barTime) {
            fromError = "M5観測の取得時刻が基準足より前です。";

            return false;
        }

        // 末尾2列の照合キーは詳細31列を省いた一覧でも取得する。
        int hashColumn = M5_OBS_COL_DETAIL_HASH;
        int uidColumn = M5_OBS_COL_DETAIL_RUN_UID;
        if (fromMarkersOnly) {
            hashColumn = M5_OBS_COL_MARKER_HASH;
            uidColumn = M5_OBS_COL_MARKER_RUN_UID;
        }

        if (DatabaseColumnType(fromRequest, hashColumn) != DATABASE_FIELD_TYPE_NULL
                && !M5ObservationColumnReader::readTextValue(fromRequest, hashColumn, fromRecord.snapshotHash)) {
            fromError = "M5観測の保存ハッシュを取得できません。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, uidColumn) != DATABASE_FIELD_TYPE_NULL
                && !M5ObservationColumnReader::readTextValue(fromRequest, uidColumn, fromRecord.runUid)) {
            fromError = "M5観測のRun UIDを取得できません。";

            return false;
        }

        fromRecord.isPreviousRun = fromRecord.runId < fromRunId;
        if (!fromMarkersOnly) {
            JpyPipConversionDao::read(fromRequest, M5_OBS_COL_JPY_START, fromRecord.jpyConversion);
        }

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_READER_MQH
