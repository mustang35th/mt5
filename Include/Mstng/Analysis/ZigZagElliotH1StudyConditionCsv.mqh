//+------------------------------------------------------------------+
//|                              ZigZagElliotH1StudyConditionCsv.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyConditionSource.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionStats.mqh>
#include <Mstng\Common\File\CsvFileWriter.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 条件別集計と安定性集計のCSV形式を管理し、完成した一時ファイルだけを公開する。
 */
class ZigZagElliotH1StudyConditionCsv {
public:
    /**
     * 安定性集計では共通55列の途中に期間ポリシーと分類の3列を追加する。
     */
    ZigZagElliotH1StudyConditionCsv(const bool fromStability) {
        this.isStability = fromStability;
        this.fieldCount = 55;
        this.schemaVersion = "H1_STUDY_CONDITION_BREAKDOWN_V1";
        this.filePattern = "mstng-zigzag-elliot-h1-study-condition-breakdown-%s-run-%I64d.csv";

        if (this.isStability) {
            this.fieldCount += 3;
            this.schemaVersion = "H1_STUDY_CONDITION_STABILITY_V1";
            this.filePattern = "mstng-zigzag-elliot-h1-study-condition-stability-%s-run-%I64d.csv";
        }
    }

    /**
     * 実際のCSV出力ファイル名を取得する。
     *
     * @param fromRunId Source Run ID。
     * @return 入力値または自動生成名。
     */
    string getConditionOutputFileName(const long fromRunId) {
        if (outputCsvFileName != "") {
            return outputCsvFileName;
        }

        return StringFormat(
            this.filePattern,
            getConditionDatabaseToken(),
            fromRunId
        );
    }

    /**
     * 全集計行を一時CSVへ完書後、最終ファイルへ置換する。
     *
     * @param fromRunInfo Source Run情報。
     * @param fromRows 集計行配列。
     * @param fromLogger ロガー。
     * @return 原子的な置換まで成功した場合true。
     */
    bool writeConditionCsvAtomically(
        ZigZagElliotH1StudySourceRunInfo &fromRunInfo,
        ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
        Logger &fromLogger
    ) {
        string headerValues[];

        if (!this.setConditionHeaderValues(headerValues, fromLogger)) {
            return false;
        }

        string fileName = this.getConditionOutputFileName(fromRunInfo.runId);
        string temporaryFileName = fileName + ".tmp";
        this.deleteConditionTemporaryCsv(temporaryFileName);
        CsvFileWriter fileWriter(
            temporaryFileName,
            outputUseCommonFolder,
            ",",
            false,
            true,
            "",
            CSV_FILE_WRITE_MODE_OVERWRITE
        );

        if (!fileWriter.writeHeader(headerValues, false)) {
            fileWriter.close();
            this.deleteConditionTemporaryCsv(temporaryFileName);
            fromLogger.error(
                __FUNCTION__,
                "Temporary CSV header write failed. file=" + temporaryFileName
            );

            return false;
        }

        int rowCount = ArraySize(fromRows);

        for (int i = 0; i < rowCount; i++) {
            string rowValues[];

            if (!this.setConditionRowValues(
                    fromRunInfo,
                    fromRows[i],
                    rowValues,
                    fromLogger
                ) || !fileWriter.writeRow(rowValues)) {
                fileWriter.close();
                this.deleteConditionTemporaryCsv(temporaryFileName);
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat("Temporary CSV row write failed. index=%d", i)
                );

                return false;
            }
        }

        fileWriter.close();
        int commonFlag = 0;

        if (outputUseCommonFolder) {
            commonFlag = FILE_COMMON;
        }

        ResetLastError();

        if (!FileMove(
                temporaryFileName,
                commonFlag,
                fileName,
                FILE_REWRITE | commonFlag
            )) {
            int moveErrorCode = GetLastError();
            this.deleteConditionTemporaryCsv(temporaryFileName);
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "CSV atomic replace failed. file=%s error=%d",
                    fileName,
                    moveErrorCode
                )
            );

            return false;
        }

        return true;
    }

private:
    /** 安定性集計の追加列を出力する場合true。 */
    bool isStability;

    /** ヘッダーとデータに共通の列数。 */
    int fieldCount;

    /** CSV先頭列のスキーマバージョン。 */
    string schemaVersion;

    /** 自動生成ファイル名の書式。 */
    string filePattern;

    /**
     * CSVヘッダーを構築する。
     *
     * @param fromValues 構築結果。
     * @param fromLogger ロガー。
     * @return 列数が正しい場合true。
     */
    bool setConditionHeaderValues(
        string &fromValues[],
        Logger &fromLogger
    ) {
        if (ArrayResize(fromValues, this.fieldCount) != this.fieldCount) {
            fromLogger.error(__FUNCTION__, "CSV field allocation failed.");

            return false;
        }

        int index = 0;
        fromValues[index++] = "csv_schema_version";
        fromValues[index++] = "source_database_file_name";
        fromValues[index++] = "source_run_id";
        fromValues[index++] = "source_run_uid";
        fromValues[index++] = "source_mode";
        fromValues[index++] = "source_server";
        fromValues[index++] = "source_analysis_version";
        fromValues[index++] = "source_analysis_input_hash";
        fromValues[index++] = "study_from_jst_time";
        fromValues[index++] = "study_to_jst_time";
        fromValues[index++] = "condition_rule_version";
        fromValues[index++] = "episode_rule_version";
        fromValues[index++] = "required_time_frames_policy";
        fromValues[index++] = "entry_price_model";
        fromValues[index++] = "outcome_price_model";
        fromValues[index++] = "spread_model";
        fromValues[index++] = "evaluation_version";
        fromValues[index++] = "horizons_text";
        fromValues[index++] = "profit_zero_epsilon_pips";

        if (this.isStability) {
            fromValues[index++] = "period_bucket_policy";
            fromValues[index++] = "dimension_type";
            fromValues[index++] = "dimension_value";
        }

        fromValues[index++] = "condition_order";
        fromValues[index++] = "condition_rule";
        fromValues[index++] = "condition_expression";
        fromValues[index++] = "side_scope";
        fromValues[index++] = "confirmation_h1_count";
        fromValues[index++] = "horizon_h1_bars";
        fromValues[index++] = "candidate_entry_count";
        fromValues[index++] = "ineligible_entry_count";
        fromValues[index++] = "eligible_entry_count";
        fromValues[index++] = "eligible_outcome_count";
        fromValues[index++] = "calculated_outcome_count";
        fromValues[index++] = "failed_outcome_count";
        fromValues[index++] = "missing_outcome_count";
        fromValues[index++] = "future_h1_gap_count";
        fromValues[index++] = "other_failure_count";
        fromValues[index++] = "calculation_coverage_percent";
        fromValues[index++] = "data_gap_rate_percent";
        fromValues[index++] = "winning_count";
        fromValues[index++] = "losing_count";
        fromValues[index++] = "breakeven_count";
        fromValues[index++] = "win_rate_percent";
        fromValues[index++] = "is_statistics_available";
        fromValues[index++] = "net_profit_sum_pips";
        fromValues[index++] = "average_gross_profit_pips";
        fromValues[index++] = "average_net_profit_pips";
        fromValues[index++] = "median_net_profit_pips";
        fromValues[index++] = "winning_net_profit_sum_pips";
        fromValues[index++] = "losing_net_profit_abs_sum_pips";
        fromValues[index++] = "profit_factor";
        fromValues[index++] = "profit_factor_status";
        fromValues[index++] = "average_mfe_pips";
        fromValues[index++] = "average_mae_pips";
        fromValues[index++] = "average_gross_profit_atr";
        fromValues[index++] = "average_net_profit_atr";
        fromValues[index++] = "average_max_profit_h1_bars";
        fromValues[index++] = "average_entry_spread_pips";

        if (index == this.fieldCount) {
            return true;
        }

        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "CSV header field count mismatch. expected=%d actual=%d",
                this.fieldCount,
                index
            )
        );

        return false;
    }

    /**
     * 利用可能なdouble値をCSV文字列へ変換する。
     *
     * @param fromValue 数値。
     * @param fromIsAvailable 利用可能な場合true。
     * @param fromDigits 小数桁数。
     * @return 利用不能時は空文字、それ以外は数値文字列。
     */
    string formatConditionOptionalDouble(
        const double fromValue,
        const bool fromIsAvailable,
        const int fromDigits
    ) {
        if (!fromIsAvailable) {
            return "";
        }

        return DoubleToString(fromValue, fromDigits);
    }

    /**
     * CSVデータ行を構築する。
     *
     * @param fromRunInfo Source Run情報。
     * @param fromRow 集計行。
     * @param fromValues 構築結果。
     * @param fromLogger ロガー。
     * @return 列数が正しい場合true。
     */
    bool setConditionRowValues(
        ZigZagElliotH1StudySourceRunInfo &fromRunInfo,
        ZigZagElliotH1StudyConditionBreakdownRow &fromRow,
        string &fromValues[],
        Logger &fromLogger
    ) {
        if (ArrayResize(fromValues, this.fieldCount) != this.fieldCount) {
            fromLogger.error(__FUNCTION__, "CSV field allocation failed.");

            return false;
        }

        int index = 0;
        bool isRateAvailable = fromRow.eligibleEntryCount > 0;
        bool isProfitFactorAvailable =
            fromRow.profitFactorStatus == "AVAILABLE";
        fromValues[index++] = this.schemaVersion;
        fromValues[index++] = sourceDatabaseFileName;
        fromValues[index++] = StringFormat("%I64d", fromRunInfo.runId);
        fromValues[index++] = fromRunInfo.runUid;
        fromValues[index++] = fromRunInfo.sourceMode;
        fromValues[index++] = fromRunInfo.sourceServer;
        fromValues[index++] = fromRunInfo.analysisVersion;
        fromValues[index++] = fromRunInfo.analysisInputHash;
        fromValues[index++] = TimeToString(
            studyFromJstTime,
            TIME_DATE | TIME_SECONDS
        );
        fromValues[index++] = TimeToString(
            studyToJstTime,
            TIME_DATE | TIME_SECONDS
        );
        fromValues[index++] = conditionRuleVersion;
        fromValues[index++] = conditionEpisodeRuleVersion;
        fromValues[index++] = conditionRequiredTimeFramesPolicy;
        fromValues[index++] = conditionEntryPriceModel;
        fromValues[index++] = conditionOutcomePriceModel;
        fromValues[index++] = conditionSpreadModel;
        fromValues[index++] = conditionEvaluationVersion;
        fromValues[index++] = studyHorizonsText;
        fromValues[index++] = DoubleToString(
            conditionProfitZeroEpsilonPips,
            10
        );

        if (this.isStability) {
            fromValues[index++] = "EPISODE_START_JST_V1";
            fromValues[index++] = fromRow.dimensionType;
            fromValues[index++] = fromRow.dimensionValue;
        }

        fromValues[index++] = IntegerToString(fromRow.conditionOrder);
        fromValues[index++] = fromRow.conditionRule;
        fromValues[index++] = fromRow.conditionExpression;
        fromValues[index++] = fromRow.sideScope;
        fromValues[index++] = IntegerToString(fromRow.confirmationH1Count);
        fromValues[index++] = IntegerToString(fromRow.horizonH1Bars);
        fromValues[index++] = StringFormat("%I64d", fromRow.candidateEntryCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.ineligibleEntryCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.eligibleEntryCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.eligibleOutcomeCount);
        fromValues[index++] = StringFormat(
            "%I64d",
            fromRow.calculatedOutcomeCount
        );
        fromValues[index++] = StringFormat("%I64d", fromRow.failedOutcomeCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.missingOutcomeCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.futureH1GapCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.otherFailureCount);
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.calculationCoveragePercent,
            isRateAvailable,
            6
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.dataGapRatePercent,
            isRateAvailable,
            6
        );
        fromValues[index++] = StringFormat("%I64d", fromRow.winningCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.losingCount);
        fromValues[index++] = StringFormat("%I64d", fromRow.breakevenCount);
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.winRatePercent,
            fromRow.isStatisticsAvailable,
            6
        );
        fromValues[index++] = IntegerToString(
            (int)fromRow.isStatisticsAvailable
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.netProfitSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageGrossProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageNetProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.medianNetProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.winningNetProfitSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.losingNetProfitAbsSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.profitFactor,
            isProfitFactorAvailable,
            8
        );
        fromValues[index++] = fromRow.profitFactorStatus;
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageMfePips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageMaePips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageGrossProfitAtr,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageNetProfitAtr,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageMaxProfitH1Bars,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[index++] = this.formatConditionOptionalDouble(
            fromRow.averageEntrySpreadPips,
            isRateAvailable,
            8
        );

        if (index == this.fieldCount) {
            return true;
        }

        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "CSV data field count mismatch. expected=%d actual=%d",
                this.fieldCount,
                index
            )
        );

        return false;
    }

    /**
     * 一時CSVを削除する。
     *
     * @param fromTemporaryFileName 一時ファイル名。
     */
    void deleteConditionTemporaryCsv(const string fromTemporaryFileName) {
        int commonFlag = 0;

        if (outputUseCommonFolder) {
            commonFlag = FILE_COMMON;
        }

        if (FileIsExist(fromTemporaryFileName, commonFlag)) {
            FileDelete(fromTemporaryFileName, commonFlag);
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH
