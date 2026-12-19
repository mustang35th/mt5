//+------------------------------------------------------------------+
//|                            ZigZagElliotAlertCorrectionMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertCorrection.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_CORRECTION_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_CORRECTION_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertCorrectionEntity.mqh>

/**
 * 履歴復元用SELECTの列番号。
 */
enum ZigZagElliotAlertCorrectionReadColumn {
    ZZE_ALERT_CORRECTION_COL_ALERT_ID = 0,
    ZZE_ALERT_CORRECTION_COL_CORRECTION_STATUS = 1,
    ZZE_ALERT_CORRECTION_COL_CORRECTION_TIME_FRAME = 2,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_DIRECTION = 3,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_DIRECTION = 4,
    ZZE_ALERT_CORRECTION_COL_SELECTED_ANALYSIS = 5,
    ZZE_ALERT_CORRECTION_COL_SELECTED_ALERT_TEXT = 6,
    ZZE_ALERT_CORRECTION_COL_SELECTED_CURRENT_ELLIOT_LABEL = 7,
    ZZE_ALERT_CORRECTION_COL_SELECTED_WAVE_SUMMARY_TEXT = 8,
    ZZE_ALERT_CORRECTION_COL_REFERENCE_PRICE = 9,
    ZZE_ALERT_CORRECTION_COL_IS_SELECTED_STOP_LOSS_AVAILABLE = 10,
    ZZE_ALERT_CORRECTION_COL_SELECTED_STOP_LOSS = 11,
    ZZE_ALERT_CORRECTION_COL_SELECTED_RISK_PIPS = 12,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC0 = 13,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC5 = 14,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC10 = 15,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC15 = 16,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LOSS_CUT_DIFF_PIPS = 17,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_LOSS_CUT_DIFF_JPY = 18,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LC0 = 19,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LC5 = 20,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LC10 = 21,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LC15 = 22,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LOSS_CUT_DIFF_PIPS = 23,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_LOSS_CUT_DIFF_JPY = 24,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_REFERENCE_POINT_TIME = 25,
    ZZE_ALERT_CORRECTION_COL_ORIGINAL_ANALYSIS_TEXT = 26,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_ANALYSIS_TEXT = 27,
    ZZE_ALERT_CORRECTION_COL_CORRECTED_ELLIOT_CSV_TEXT = 28,
    ZZE_ALERT_CORRECTION_COL_COMPARISON_HASH = 29,
    ZZE_ALERT_CORRECTION_COL_CREATED_AT = 30,
    ZZE_ALERT_CORRECTION_COL_CREATED_AT_TEXT = 31
};

/**
 * アラート補正情報の保存列・バインドと履歴表示用の読込列・復元を管理する。
 * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。
 */
class ZigZagElliotAlertCorrectionMapper {
public:
    /**
     * INSERTのバインド順に保存列を返す。
     */
    static string getInsertColumns() {
        string columns = "alert_id,correction_status,correction_time_frame,original_direction,corrected_direction";
        columns += ",selected_analysis,selected_alert_text,selected_current_elliot_label";
        columns += ",selected_wave_summary_text,reference_price,is_selected_stop_loss_available";
        columns += ",selected_stop_loss,selected_risk_pips,original_lc0,original_lc5,original_lc10";
        columns += ",original_lc15,original_loss_cut_diff_pips,original_loss_cut_diff_jpy,corrected_lc0";
        columns += ",corrected_lc5,corrected_lc10,corrected_lc15,corrected_loss_cut_diff_pips";
        columns += ",corrected_loss_cut_diff_jpy,corrected_reference_point_time,original_analysis_text";
        columns += ",corrected_analysis_text,corrected_elliot_csv_text,comparison_hash,created_at";
        columns += ",created_at_text";

        return columns;
    }

    /**
     * 保存列と同じ順にバインドする。
     */
    static bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotAlertCorrectionEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = true;
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.alertId)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctionStatus)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctionTimeFrame)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalDirection)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedDirection)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.selectedAnalysis);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.selectedAlertText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.selectedCurrentElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.selectedWaveSummaryText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.referencePrice)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isSelectedStopLossAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.selectedStopLoss);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.selectedRiskPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalLc0)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalLc5)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalLc10)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalLc15)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.originalLossCutDiffPips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.originalLossCutDiffJpy)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLc0)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLc5)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLc10)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLc15)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLossCutDiffPips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.correctedLossCutDiffJpy);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, (long)fromEntity.correctedReferencePointTime);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.originalAnalysisText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedAnalysisText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.correctedElliotCsvText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.comparisonHash);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, (long)fromEntity.createdAt);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText);
        }

        return isBound && index == 32;
    }

    /**
     * 履歴の読取列を固定順で取得する。
     */
    static string getSelectColumns() {
        return "alert_id,correction_status,correction_time_frame,original_direction,corrected_direction"
            + ",selected_analysis,selected_alert_text,selected_current_elliot_label"
            + ",selected_wave_summary_text,reference_price,is_selected_stop_loss_available"
            + ",selected_stop_loss,selected_risk_pips,original_lc0,original_lc5,original_lc10"
            + ",original_lc15,original_loss_cut_diff_pips,original_loss_cut_diff_jpy,corrected_lc0"
            + ",corrected_lc5,corrected_lc10,corrected_lc15,corrected_loss_cut_diff_pips"
            + ",corrected_loss_cut_diff_jpy,corrected_reference_point_time,original_analysis_text"
            + ",corrected_analysis_text,corrected_elliot_csv_text,comparison_hash,created_at"
            + ",created_at_text";
    }

    /**
     * 必須列の型と値を確認して履歴を復元する。
     */
    static bool readEntity(const int fromRequest, ZigZagElliotAlertCorrectionEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ALERT_ID, fromEntity.alertId)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTION_STATUS, fromEntity.correctionStatus)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTION_TIME_FRAME, fromEntity.correctionTimeFrame)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_DIRECTION, fromEntity.originalDirection)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_DIRECTION, fromEntity.correctedDirection)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_ANALYSIS, fromEntity.selectedAnalysis)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_ALERT_TEXT, fromEntity.selectedAlertText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_CURRENT_ELLIOT_LABEL, fromEntity.selectedCurrentElliotLabel)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_WAVE_SUMMARY_TEXT, fromEntity.selectedWaveSummaryText)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_REFERENCE_PRICE, fromEntity.referencePrice)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_CORRECTION_COL_IS_SELECTED_STOP_LOSS_AVAILABLE, fromEntity.isSelectedStopLossAvailable)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_STOP_LOSS, fromEntity.selectedStopLoss)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_SELECTED_RISK_PIPS, fromEntity.selectedRiskPips)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC0, fromEntity.originalLc0)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC5, fromEntity.originalLc5)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC10, fromEntity.originalLc10)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LC15, fromEntity.originalLc15)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LOSS_CUT_DIFF_PIPS, fromEntity.originalLossCutDiffPips)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_LOSS_CUT_DIFF_JPY, fromEntity.originalLossCutDiffJpy)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LC0, fromEntity.correctedLc0)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LC5, fromEntity.correctedLc5)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LC10, fromEntity.correctedLc10)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LC15, fromEntity.correctedLc15)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LOSS_CUT_DIFF_PIPS, fromEntity.correctedLossCutDiffPips)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_LOSS_CUT_DIFF_JPY, fromEntity.correctedLossCutDiffJpy)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_REFERENCE_POINT_TIME, fromEntity.correctedReferencePointTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_ORIGINAL_ANALYSIS_TEXT, fromEntity.originalAnalysisText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_ANALYSIS_TEXT, fromEntity.correctedAnalysisText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CORRECTED_ELLIOT_CSV_TEXT, fromEntity.correctedElliotCsvText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_COMPARISON_HASH, fromEntity.comparisonHash)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CREATED_AT, fromEntity.createdAt)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_CORRECTION_COL_CREATED_AT_TEXT, fromEntity.createdAtText);
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_CORRECTION_MAPPER_MQH
