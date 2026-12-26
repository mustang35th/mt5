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
    template<typename ObservationRow>
    static bool appendRow(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            ObservationRow &fromRecords[], M5ObservationRecordBuffer &fromBuffer,
            string &fromError, const bool fromSummaryOnly, const bool fromNavigationOnly = false) {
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
                    fromAnalysisVersion, fromAnalysisHash, fromRecords[count], fromError, fromSummaryOnly, fromNavigationOnly)) {
                return false;
            }

            if (count > 0 && fromRecords[count - 1].barTime == fromRecords[count].barTime) {
                fromError = "同じRun・M5時刻の観測が重複しています。";

                return false;
            }

            fromBuffer.accept();
        }

        if (fromNavigationOnly) {
            return true;
        }

        return restoreDetails(fromRequest, fromRecords[fromBuffer.getCount() - 1], fromError,
            fromSummaryOnly, count != fromBuffer.getCount());
    }

private:
    /**
     * 時間足を含むSQLと軽量一覧の組み合わせは読込設定の不整合として扱う。
     */
    static bool restoreDetails(const int fromRequest, M5ObservationSummary &fromRecord, string &fromError,
            const bool fromSummaryOnly, const bool fromNewRecord) {
        fromError = "M5観測の一覧に詳細列を読み込めません。";

        return false;
    }

    /**
     * 新しい親観測で換算情報を復元し、時間足ごとの行を読み込む。
     */
    static bool restoreDetails(const int fromRequest, M5ObservationHistoryRecord &fromRecord, string &fromError,
            const bool fromSummaryOnly, const bool fromNewRecord) {
        if (fromNewRecord && !fromSummaryOnly) {
            JpyPipConversionDao::read(fromRequest, M5_OBS_COL_JPY_START, fromRecord.jpyConversion);
        }

        if (DatabaseColumnType(fromRequest, M5_OBS_COL_FRAME_ID) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return M5ObservationFrameReader::readFrame(fromRequest, fromRecord, fromError, fromSummaryOnly);
    }

    /**
     * 親観測の時刻とRunに対する整合を確認する。
     */
    static bool readParent(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationSummary &fromRecord, string &fromError, const bool fromSummaryOnly,
            const bool fromNavigationOnly) {
        long anchorTimeFrame = 0;
        long timeFrameCount = 0;
        long metricsCount = 0;
        string capturePhase = "";
        string analysisVersion = "";
        string analysisHash = "";

        int anchorColumn = M5_OBS_COL_ANCHOR_TIME_FRAME;
        int phaseColumn = M5_OBS_COL_CAPTURE_PHASE;
        int countColumn = M5_OBS_COL_FRAME_COUNT;
        int versionColumn = M5_OBS_COL_ANALYSIS_VERSION;
        int analysisHashColumn = M5_OBS_COL_ANALYSIS_HASH;
        if (fromNavigationOnly) {
            anchorColumn = M5_OBS_COL_NAV_ANCHOR_TIME_FRAME;
            phaseColumn = M5_OBS_COL_NAV_CAPTURE_PHASE;
            countColumn = M5_OBS_COL_NAV_FRAME_COUNT;
            versionColumn = M5_OBS_COL_NAV_ANALYSIS_VERSION;
            analysisHashColumn = M5_OBS_COL_NAV_ANALYSIS_HASH;
        }

        if (!M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_RUN_ID, fromRecord.runId)
                || fromRecord.runId <= 0 || fromRecord.runId > fromRunId
                || !M5ObservationColumnReader::readTimeValue(fromRequest, M5_OBS_COL_BAR_TIME, fromRecord.barTime) || fromRecord.barTime <= 0
                || fromRecord.barTime > fromKnownTime
                || !M5ObservationColumnReader::readOptionalTime(fromRequest, M5_OBS_COL_JST_TIME, fromRecord.jstTime)
                || !M5ObservationColumnReader::readOptionalTime(fromRequest, M5_OBS_COL_CAPTURE_TIME, fromRecord.captureTime)
                || fromRecord.captureTime > fromKnownTime
                || !M5ObservationColumnReader::readLongValue(fromRequest, anchorColumn, anchorTimeFrame) || anchorTimeFrame != PERIOD_M5
                || !M5ObservationColumnReader::readTextValue(fromRequest, phaseColumn, capturePhase) || capturePhase != "BAR_OPEN_FIRST_SUCCESS"
                || !M5ObservationColumnReader::readLongValue(fromRequest, countColumn, timeFrameCount) || timeFrameCount != 7
                || !M5ObservationColumnReader::readTextValue(fromRequest, versionColumn, analysisVersion) || analysisVersion != fromAnalysisVersion
                || !M5ObservationColumnReader::readTextValue(fromRequest, analysisHashColumn, analysisHash) || analysisHash != fromAnalysisHash) {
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
        if (fromNavigationOnly) {
            hashColumn = M5_OBS_COL_NAV_HASH;
            uidColumn = M5_OBS_COL_NAV_RUN_UID;
        } else if (fromSummaryOnly) {
            hashColumn = M5_OBS_COL_SUMMARY_HASH;
            uidColumn = M5_OBS_COL_SUMMARY_RUN_UID;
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

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_READER_MQH
