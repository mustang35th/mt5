//+------------------------------------------------------------------+
//|                              ZigZagElliotH1StudyConditionCsv.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyConditionSource.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionStats.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyStatisticsCsv.mqh>
#include <Mstng\Analysis\ZigZagElliotReportCsvWriter.mqh>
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
        this.fieldCount = 22 + h1StudyStatisticsFieldCount;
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
        ZigZagElliotReportCsvWriter fileWriter(fileName, outputUseCommonFolder);

        if (!fileWriter.writeHeader(headerValues)) {
            fromLogger.error(
                __FUNCTION__,
                "Temporary CSV header write failed. file=" + fileName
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
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat("Temporary CSV row write failed. index=%d", i)
                );

                return false;
            }
        }

        return fileWriter.commit(fromLogger);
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
        ZigZagElliotH1StudyStatisticsCsv::appendHeader(fromValues, index);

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
        ZigZagElliotH1StudyStatisticsCsv::appendRow(fromRow, fromValues, index);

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
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_CSV_MQH
