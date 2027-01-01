//+------------------------------------------------------------------+
//|                           ZigZagElliotH1StudyOutcomeRunQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_OUTCOME_RUN_QUERY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_OUTCOME_RUN_QUERY_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyReportAxis.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * H1研究の基準集計と確認本数比較で使用する完了済みOutcome Run。
 */
struct ZigZagElliotH1StudyOutcomeRunInfo {
    /** Outcome Run ID。 */
    long id;

    /** Outcome Runの一意キー。 */
    string runKey;

    /** 参照元H1推移DBファイル名。 */
    string sourceDatabaseFileName;

    /** 参照元H1推移Run ID。 */
    long sourceRunId;

    /** 参照元H1推移Run UID。 */
    string sourceRunUid;

    /** 研究対象開始JST。 */
    datetime studyFromJstTime;

    /** 研究対象終了JSTの対象外境界。 */
    datetime studyToJstTime;

    /** 連続シグナル判定ルールバージョン。 */
    string signalRuleVersion;

    /** 研究用エントリー価格モデル。 */
    string entryPriceModel;

    /** Outcome価格モデル。 */
    string outcomePriceModel;

    /** Spread控除モデル。 */
    string spreadModel;

    /** 将来成績計算ロジックバージョン。 */
    string evaluationVersion;

    /** 評価期間一覧。 */
    string horizonsText;

    /** Run状態。 */
    string status;

    /** Runへ記録されたEntry総数。 */
    long totalEntryCount;

    /** Runへ記録された研究対象Entry数。 */
    long researchEligibleEntryCount;

    /** Runへ記録されたOutcome総数。 */
    long totalOutcomeCount;

    /** Runへ記録された計算成功Outcome数。 */
    long calculatedOutcomeCount;

    /** Runへ記録された計算不能Outcome数。 */
    long failedOutcomeCount;

    /**
     * 全フィールドを初期化する。
     */
    void reset() {
        this.id = 0;
        this.runKey = "";
        this.sourceDatabaseFileName = "";
        this.sourceRunId = 0;
        this.sourceRunUid = "";
        this.studyFromJstTime = 0;
        this.studyToJstTime = 0;
        this.signalRuleVersion = "";
        this.entryPriceModel = "";
        this.outcomePriceModel = "";
        this.spreadModel = "";
        this.evaluationVersion = "";
        this.horizonsText = "";
        this.status = "";
        this.totalEntryCount = 0;
        this.researchEligibleEntryCount = 0;
        this.totalOutcomeCount = 0;
        this.calculatedOutcomeCount = 0;
        this.failedOutcomeCount = 0;
    }
};

/**
 * H1研究の完了Runを取得し、保存済みの件数と照合する。
 */
class ZigZagElliotH1StudyOutcomeRunQuery {
public:
    /**
     * 集計対象の完了Runを選択する。
     *
     * @param fromDatabaseHandle Outcome DBハンドル。
     * @param fromOutcomeRunId 指定Run ID。0の場合は完了Runが1件の場合のみ選択。
     * @param fromRunInfo 選択結果。
     * @param fromLogger ロガー。
     * @return 1件のRunを選択できた場合true。
     */
    static bool selectRun(
        const int fromDatabaseHandle,
        const long fromOutcomeRunId,
        ZigZagElliotH1StudyOutcomeRunInfo &fromRunInfo,
        Logger &fromLogger
    ) {
        fromRunInfo.reset();
        string sql = "SELECT id, run_key, source_database_file_name,";
        sql += " source_run_id, source_run_uid, study_from_jst_time,";
        sql += " study_to_jst_time, signal_rule_version, entry_price_model,";
        sql += " spread_model, evaluation_version, horizons_text, status,";
        sql += " total_entry_count, research_eligible_entry_count,";
        sql += " total_outcome_count, calculated_outcome_count,";
        sql += " failed_outcome_count ";
        sql += "FROM zigzag_elliot_h1_study_outcome_runs ";
        sql += "WHERE status = 'COMPLETED' AND (?1 = 0 OR id = ?1) ";
        sql += "ORDER BY id ASC";

        ResetLastError();
        int requestHandle = DatabasePrepare(fromDatabaseHandle, sql);

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseBind(requestHandle, 0, fromOutcomeRunId)) {
            int bindErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseBind failed. error=%d", bindErrorCode)
            );

            return false;
        }

        int runCount = 0;

        while (true) {
            ResetLastError();

            if (!DatabaseRead(requestHandle)) {
                int readErrorCode = GetLastError();
                DatabaseFinalize(requestHandle);

                if (readErrorCode != ERR_DATABASE_NO_MORE_DATA) {
                    fromLogger.error(
                        __FUNCTION__,
                        StringFormat(
                            "DatabaseRead failed. error=%d",
                            readErrorCode
                        )
                    );

                    return false;
                }

                break;
            }

            runCount++;

            if (runCount > 1) {
                DatabaseFinalize(requestHandle);
                fromLogger.error(
                    __FUNCTION__,
                    "outcomeRunId=0 requires exactly one completed Run."
                );

                return false;
            }

            if (!readRunInfo(requestHandle, fromRunInfo, fromLogger)) {
                DatabaseFinalize(requestHandle);

                return false;
            }
        }

        if (runCount != 1) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "Completed Outcome Run was not selected. requested=%I64d",
                    fromOutcomeRunId
                )
            );

            return false;
        }

        if (fromRunInfo.id <= 0
                || fromRunInfo.runKey == ""
                || fromRunInfo.sourceDatabaseFileName == ""
                || fromRunInfo.sourceRunId <= 0
                || fromRunInfo.sourceRunUid == ""
                || fromRunInfo.studyFromJstTime <= 0
                || fromRunInfo.studyToJstTime <= fromRunInfo.studyFromJstTime
                || fromRunInfo.signalRuleVersion == ""
                || fromRunInfo.entryPriceModel == ""
                || fromRunInfo.spreadModel == ""
                || fromRunInfo.evaluationVersion == ""
                || fromRunInfo.horizonsText != studyHorizonsText
                || fromRunInfo.status != "COMPLETED") {
            fromLogger.error(
                __FUNCTION__,
                "Selected Outcome Run metadata is invalid."
            );

            return false;
        }

        fromLogger.info(
            __FUNCTION__,
            StringFormat(
                "Completed Outcome Run was selected. outcomeRunId=%I64d sourceRunId=%I64d",
                fromRunInfo.id,
                fromRunInfo.sourceRunId
            )
        );

        return true;
    }

    /**
     * Runカウンタ、Outcome構成およびEpisode確認本数を検証する。
     *
     * @param fromDatabaseHandle Outcome DBハンドル。
     * @param fromRunInfo 選択したRun。
     * @param fromCheckEpisodes 確認本数の比較時のみEpisode構成も検査する。
     * @param fromLogger ロガー。
     * @return 集計へ使用可能な場合true。
     */
    static bool validateRunData(
        const int fromDatabaseHandle,
        ZigZagElliotH1StudyOutcomeRunInfo &fromRunInfo,
        const bool fromCheckEpisodes,
        Logger &fromLogger
    ) {
        string sql = "SELECT ";
        sql += "(SELECT COUNT(*) FROM zigzag_elliot_h1_study_entries ";
        sql += "WHERE outcome_run_id = ?1),";
        sql += "(SELECT COALESCE(SUM(is_research_eligible), 0) ";
        sql += "FROM zigzag_elliot_h1_study_entries ";
        sql += "WHERE outcome_run_id = ?1),";
        sql += "(SELECT COUNT(*) FROM zigzag_elliot_h1_study_outcomes AS o ";
        sql += "JOIN zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "WHERE e.outcome_run_id = ?1),";
        sql += "(SELECT COALESCE(SUM(o.is_calculated), 0) ";
        sql += "FROM zigzag_elliot_h1_study_outcomes AS o ";
        sql += "JOIN zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "WHERE e.outcome_run_id = ?1),";
        sql += "(SELECT COALESCE(SUM(1 - o.is_calculated), 0) ";
        sql += "FROM zigzag_elliot_h1_study_outcomes AS o ";
        sql += "JOIN zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "WHERE e.outcome_run_id = ?1),";
        sql += "(SELECT COUNT(*) FROM (SELECT e.id FROM ";
        sql += "zigzag_elliot_h1_study_entries AS e LEFT JOIN ";
        sql += "zigzag_elliot_h1_study_outcomes AS o ON o.entry_id = e.id ";
        sql += "WHERE e.outcome_run_id = ?1 GROUP BY e.id ";
        sql += "HAVING COUNT(o.id) <> 4)),";
        sql += "(SELECT COUNT(*) FROM zigzag_elliot_h1_study_outcomes AS o ";
        sql += "JOIN zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "JOIN zigzag_elliot_h1_study_outcome_runs AS r ";
        sql += "ON r.id = e.outcome_run_id WHERE e.outcome_run_id = ?1 AND (";
        sql += "e.signal_rule_version <> r.signal_rule_version OR ";
        sql += "e.entry_price_model <> r.entry_price_model OR ";
        sql += "e.spread_model <> r.spread_model OR ";
        sql += "e.evaluation_version <> r.evaluation_version OR ";
        sql += "o.spread_model <> r.spread_model OR ";
        sql += "o.evaluation_version <> r.evaluation_version OR ";
        sql += "o.price_model = '' OR ";
        sql += "(o.is_calculated = 1 AND o.data_status <> 'READY') OR ";
        sql += "(o.is_calculated = 0 AND o.data_status = 'READY'))),";
        sql += "(SELECT COUNT(DISTINCT o.price_model) FROM ";
        sql += "zigzag_elliot_h1_study_outcomes AS o JOIN ";
        sql += "zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "WHERE e.outcome_run_id = ?1),";
        sql += "(SELECT COALESCE(MIN(o.price_model), '') FROM ";
        sql += "zigzag_elliot_h1_study_outcomes AS o JOIN ";
        sql += "zigzag_elliot_h1_study_entries AS e ON e.id = o.entry_id ";
        sql += "WHERE e.outcome_run_id = ?1)";

        if (fromCheckEpisodes) {
            sql += ",(SELECT COUNT(*) FROM (SELECT signal_start_observation_id,";
            sql += " MIN(episode_h1_count) AS min_episode_h1_count,";
            sql += " MAX(episode_h1_count) AS max_episode_h1_count,";
            sql += " COUNT(*) AS entry_count,";
            sql += " SUM(CASE WHEN confirmation_h1_count = 1 THEN 1 ELSE 0 END)";
            sql += " AS confirmation1_count,";
            sql += " SUM(CASE WHEN confirmation_h1_count = 2 THEN 1 ELSE 0 END)";
            sql += " AS confirmation2_count,";
            sql += " SUM(CASE WHEN confirmation_h1_count = 3 THEN 1 ELSE 0 END)";
            sql += " AS confirmation3_count,";
            sql += " COUNT(DISTINCT signal_end_observation_id) AS end_count,";
            sql += " COUNT(DISTINCT symbol_name) AS symbol_count,";
            sql += " COUNT(DISTINCT side) AS side_count ";
            sql += "FROM zigzag_elliot_h1_study_entries ";
            sql += "WHERE outcome_run_id = ?1 GROUP BY signal_start_observation_id ";
            sql += "HAVING min_episode_h1_count <> max_episode_h1_count OR ";
            sql += "entry_count <> MIN(min_episode_h1_count, 3) OR ";
            sql += "confirmation1_count <> 1 OR ";
            sql += "confirmation2_count <> CASE WHEN min_episode_h1_count >= 2 ";
            sql += "THEN 1 ELSE 0 END OR ";
            sql += "confirmation3_count <> CASE WHEN min_episode_h1_count >= 3 ";
            sql += "THEN 1 ELSE 0 END OR end_count <> 1 OR symbol_count <> 1 ";
            sql += "OR side_count <> 1))";
        }

        ResetLastError();
        int requestHandle = DatabasePrepare(fromDatabaseHandle, sql);

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseBind(requestHandle, 0, fromRunInfo.id)) {
            int bindErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseBind failed. error=%d", bindErrorCode)
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseRead(requestHandle)) {
            int readErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseRead failed. error=%d", readErrorCode)
            );

            return false;
        }

        long entryCount = 0;
        long eligibleEntryCount = 0;
        long outcomeCount = 0;
        long calculatedCount = 0;
        long failedCount = 0;
        long incompleteEntryCount = 0;
        long metadataMismatchCount = 0;
        long priceModelCount = 0;
        string outcomePriceModel = "";
        long invalidEpisodeCount = 0;
        bool isRead = DatabaseColumnLong(requestHandle, 0, entryCount);

        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 1, eligibleEntryCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 2, outcomeCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 3, calculatedCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 4, failedCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 5, incompleteEntryCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 6, metadataMismatchCount);
        }
        if (isRead) {
            isRead = DatabaseColumnLong(requestHandle, 7, priceModelCount);
        }
        if (isRead) {
            isRead = DatabaseColumnText(requestHandle, 8, outcomePriceModel);
        }
        if (isRead && fromCheckEpisodes) {
            isRead = DatabaseColumnLong(requestHandle, 9, invalidEpisodeCount);
        }

        int columnErrorCode = GetLastError();
        DatabaseFinalize(requestHandle);

        if (!isRead) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseColumn read failed. error=%d", columnErrorCode)
            );

            return false;
        }

        bool isConsistent = entryCount == fromRunInfo.totalEntryCount
            && eligibleEntryCount == fromRunInfo.researchEligibleEntryCount
            && outcomeCount == fromRunInfo.totalOutcomeCount
            && calculatedCount == fromRunInfo.calculatedOutcomeCount
            && failedCount == fromRunInfo.failedOutcomeCount
            && incompleteEntryCount == 0
            && metadataMismatchCount == 0
            && priceModelCount == 1
            && outcomePriceModel != ""
            && invalidEpisodeCount == 0;

        if (!isConsistent) {
            string message = StringFormat(
                "Outcome Run data mismatch. entries=%I64d/%I64d eligible=%I64d/%I64d outcomes=%I64d/%I64d calculated=%I64d/%I64d failed=%I64d/%I64d incomplete=%I64d metadata=%I64d priceModels=%I64d",
                entryCount,
                fromRunInfo.totalEntryCount,
                eligibleEntryCount,
                fromRunInfo.researchEligibleEntryCount,
                outcomeCount,
                fromRunInfo.totalOutcomeCount,
                calculatedCount,
                fromRunInfo.calculatedOutcomeCount,
                failedCount,
                fromRunInfo.failedOutcomeCount,
                incompleteEntryCount,
                metadataMismatchCount,
                priceModelCount
            );

            if (fromCheckEpisodes) {
                message += StringFormat(" invalidEpisodes=%I64d", invalidEpisodeCount);
            }

            fromLogger.error(__FUNCTION__, message);

            return false;
        }

        fromRunInfo.outcomePriceModel = outcomePriceModel;

        return true;
    }

private:
    /**
     * 現在行からRun情報を読み取る。
     *
     * @param fromRequestHandle SQL要求ハンドル。
     * @param fromRunInfo 読取先。
     * @param fromLogger ロガー。
     * @return 全列を読み取れた場合true。
     */
    static bool readRunInfo(
        const int fromRequestHandle,
        ZigZagElliotH1StudyOutcomeRunInfo &fromRunInfo,
        Logger &fromLogger
    ) {
        fromRunInfo.reset();
        long studyFromJstTimeValue = 0;
        long studyToJstTimeValue = 0;
        bool isRead = DatabaseColumnLong(fromRequestHandle, 0, fromRunInfo.id);

        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                1,
                fromRunInfo.runKey
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                2,
                fromRunInfo.sourceDatabaseFileName
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                3,
                fromRunInfo.sourceRunId
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                4,
                fromRunInfo.sourceRunUid
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                5,
                studyFromJstTimeValue
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                6,
                studyToJstTimeValue
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                7,
                fromRunInfo.signalRuleVersion
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                8,
                fromRunInfo.entryPriceModel
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                9,
                fromRunInfo.spreadModel
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                10,
                fromRunInfo.evaluationVersion
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                11,
                fromRunInfo.horizonsText
            );
        }
        if (isRead) {
            isRead = DatabaseColumnText(
                fromRequestHandle,
                12,
                fromRunInfo.status
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                13,
                fromRunInfo.totalEntryCount
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                14,
                fromRunInfo.researchEligibleEntryCount
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                15,
                fromRunInfo.totalOutcomeCount
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                16,
                fromRunInfo.calculatedOutcomeCount
            );
        }
        if (isRead) {
            isRead = DatabaseColumnLong(
                fromRequestHandle,
                17,
                fromRunInfo.failedOutcomeCount
            );
        }

        if (!isRead) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseColumn read failed. error=%d", GetLastError())
            );

            return false;
        }

        fromRunInfo.studyFromJstTime = (datetime)studyFromJstTimeValue;
        fromRunInfo.studyToJstTime = (datetime)studyToJstTimeValue;

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_OUTCOME_RUN_QUERY_MQH
