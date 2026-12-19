//+------------------------------------------------------------------+
//|                                      ZigZagElliotAlertMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/Alert.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertEntity.mqh>

/**
 * 履歴復元用SELECTの列番号。
 */
enum ZigZagElliotAlertReadColumn {
    ZZE_ALERT_MAIN_COL_ID = 0,
    ZZE_ALERT_MAIN_COL_RUN_ID = 1,
    ZZE_ALERT_MAIN_COL_SERVER_TIME = 2,
    ZZE_ALERT_MAIN_COL_SERVER_TIME_TEXT = 3,
    ZZE_ALERT_MAIN_COL_JST_TIME = 4,
    ZZE_ALERT_MAIN_COL_JST_TIME_TEXT = 5,
    ZZE_ALERT_MAIN_COL_CURRENT_BAR_TIME = 6,
    ZZE_ALERT_MAIN_COL_CURRENT_BAR_TIME_TEXT = 7,
    ZZE_ALERT_MAIN_COL_SIGNAL_REFERENCE_POINT_TIME = 8,
    ZZE_ALERT_MAIN_COL_SIGNAL_REFERENCE_POINT_TIME_TEXT = 9,
    ZZE_ALERT_MAIN_COL_SYMBOL_NAME = 10,
    ZZE_ALERT_MAIN_COL_TIME_FRAME = 11,
    ZZE_ALERT_MAIN_COL_TIME_FRAME_TEXT = 12,
    ZZE_ALERT_MAIN_COL_SIDE = 13,
    ZZE_ALERT_MAIN_COL_IS_ALERT = 14,
    ZZE_ALERT_MAIN_COL_IS_ENTRY = 15,
    ZZE_ALERT_MAIN_COL_ENTRY_RESULT = 16,
    ZZE_ALERT_MAIN_COL_SIGNAL_COUNT = 17,
    ZZE_ALERT_MAIN_COL_ENTRY_COUNT = 18,
    ZZE_ALERT_MAIN_COL_IS_ENTRY_EVALUATED = 19,
    ZZE_ALERT_MAIN_COL_CURRENT_ELLIOT_LABEL = 20,
    ZZE_ALERT_MAIN_COL_REFERENCE_PRICE = 21,
    ZZE_ALERT_MAIN_COL_IS_STOP_LOSS_AVAILABLE = 22,
    ZZE_ALERT_MAIN_COL_STOP_LOSS = 23,
    ZZE_ALERT_MAIN_COL_RISK_PIPS = 24,
    ZZE_ALERT_MAIN_COL_SPREAD_PIPS = 25,
    ZZE_ALERT_MAIN_COL_ALERT_TITLE = 26,
    ZZE_ALERT_MAIN_COL_ALERT_TEXT = 27,
    ZZE_ALERT_MAIN_COL_WAVE_SUMMARY_TEXT = 28
};

/**
 * アラート本体の保存列・バインドと履歴表示用の読込列・復元を管理する。
 * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。
 */
class ZigZagElliotAlertMapper {
public:
    /**
     * INSERTのバインド順に保存列を返す。
     */
    static string getInsertColumns() {
        string columns = "run_id, event_uid, market_signal_key, snapshot_hash, server_time, server_time_text";
        columns += ", jst_time, jst_time_text, current_bar_time, current_bar_time_text";
        columns += ", signal_reference_point_time, signal_reference_point_time_text, symbol_name, time_frame";
        columns += ", time_frame_text, magic_number, strategy, side, is_judge, signal_count, entry_count";
        columns += ", is_entry_count_match, is_entry_evaluated, is_alert, is_entry, entry_result, is_send_mail";
        columns += ", current_elliot_label, is_entry_wave, close_ema200_diff_pips, max_close_ema200_diff_pips";
        columns += ", is_ema200_distance_within, w1_confirmation_mode, w1_confirmation_state";
        columns += ", is_w1_confirmation_available, is_w1_confirmation_valid, is_w1_direction_matched";
        columns += ", w1_ema200_direction, is_w1_ema200_matched, is_w1_confirmation_passed";
        columns += ", h1_direction_alignment_mode, h1_direction_alignment_state";
        columns += ", is_h1_direction_alignment_available, is_h1_direction_alignment_valid";
        columns += ", h1_direction_alignment_direction, is_h1_mn1_direction_matched";
        columns += ", is_h1_w1_direction_matched, is_h1_direction_alignment_passed, spread_pips";
        columns += ", is_currency_strength_enabled, currency_strength_status, is_currency_strength_available";
        columns += ", currency_strength_calculation_version, currency_strength_run_id";
        columns += ", currency_strength_source_mode, currency_strength_target_m5_bar_time";
        columns += ", currency_strength_m5_bar_time, base_currency, base_long_medium_rank";
        columns += ", base_medium_short_rank, quote_currency, quote_long_medium_rank, quote_medium_short_rank";
        columns += ", long_medium_rank_difference, medium_short_rank_difference, reference_price";
        columns += ", is_stop_loss_available, stop_loss, risk_pips, h1_structure_rank, is_h1_structure_valid";
        columns += ", is_h1_structure_late, is_h1_direction_exception, alert_title, alert_text";
        columns += ", wave_summary_text, elliot_csv_text, created_at, created_at_text";

        return columns;
    }

    /**
     * 保存列と同じ順にバインドする。
     */
    static bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = true;
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.runId)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.eventUid)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.marketSignalKey)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.snapshotHash)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.serverTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.serverTimeText);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.jstTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.jstTimeText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentBarTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentBarTimeText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.signalReferencePointTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.signalReferencePointTimeText);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.symbolName)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrame)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.magicNumber)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.strategy)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.side);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isJudge)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.signalCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.entryCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isEntryCountMatch)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isEntryEvaluated)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isAlert);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isEntry)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.entryResult)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isSendMail)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isEntryWave)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.closeEma200DiffPips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.maxCloseEma200DiffPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200DistanceWithin)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.w1ConfirmationMode)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.w1ConfirmationState)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isW1ConfirmationAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isW1ConfirmationValid);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isW1DirectionMatched)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.w1Ema200Direction)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isW1Ema200Matched)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isW1ConfirmationPassed)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.h1DirectionAlignmentMode)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.h1DirectionAlignmentState);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isH1DirectionAlignmentAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1DirectionAlignmentValid)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.h1DirectionAlignmentDirection)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1Mn1DirectionMatched)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1W1DirectionMatched)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1DirectionAlignmentPassed);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.spreadPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isCurrencyStrengthEnabled)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthStatus)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isCurrencyStrengthAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthCalculationVersion)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthRunId);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthSourceMode)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthTargetM5BarTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currencyStrengthM5BarTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.baseCurrency)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.baseLongMediumRank)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.baseMediumShortRank);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.quoteCurrency)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.quoteLongMediumRank)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.quoteMediumShortRank)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.longMediumRankDifference)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.mediumShortRankDifference)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.referencePrice);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isStopLossAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stopLoss)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.riskPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.h1StructureRank)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1StructureValid)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isH1StructureLate);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isH1DirectionException)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.alertTitle)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.alertText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.waveSummaryText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.elliotCsvText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText);
        }

        return isBound && index == 79;
    }

    /**
     * 履歴の読取列を固定順で取得する。
     */
    static string getSelectColumns() {
        return "id,run_id,server_time,server_time_text,jst_time,jst_time_text,current_bar_time"
            + ",current_bar_time_text,signal_reference_point_time,signal_reference_point_time_text"
            + ",symbol_name,time_frame,time_frame_text,side,is_alert,is_entry,entry_result,signal_count"
            + ",entry_count,is_entry_evaluated,current_elliot_label,reference_price"
            + ",is_stop_loss_available,stop_loss,risk_pips,spread_pips,alert_title,alert_text"
            + ",wave_summary_text";
    }

    /**
     * 必須列の型と値を確認して履歴を復元する。
     */
    static bool readEntity(const int fromRequest, ZigZagElliotAlertEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_MAIN_COL_ID, fromEntity.id)
            && SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_MAIN_COL_RUN_ID, fromEntity.runId)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_MAIN_COL_SERVER_TIME, fromEntity.serverTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_SERVER_TIME_TEXT, fromEntity.serverTimeText)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_MAIN_COL_JST_TIME, fromEntity.jstTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_JST_TIME_TEXT, fromEntity.jstTimeText)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_MAIN_COL_CURRENT_BAR_TIME, fromEntity.currentBarTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_CURRENT_BAR_TIME_TEXT, fromEntity.currentBarTimeText)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_MAIN_COL_SIGNAL_REFERENCE_POINT_TIME, fromEntity.signalReferencePointTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_SIGNAL_REFERENCE_POINT_TIME_TEXT, fromEntity.signalReferencePointTimeText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_SYMBOL_NAME, fromEntity.symbolName)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_MAIN_COL_TIME_FRAME, fromEntity.timeFrame)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_TIME_FRAME_TEXT, fromEntity.timeFrameText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_SIDE, fromEntity.side)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_MAIN_COL_IS_ALERT, fromEntity.isAlert)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_MAIN_COL_IS_ENTRY, fromEntity.isEntry)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_ENTRY_RESULT, fromEntity.entryResult)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_MAIN_COL_SIGNAL_COUNT, fromEntity.signalCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_MAIN_COL_ENTRY_COUNT, fromEntity.entryCount)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_MAIN_COL_IS_ENTRY_EVALUATED, fromEntity.isEntryEvaluated)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_CURRENT_ELLIOT_LABEL, fromEntity.currentElliotLabel)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_MAIN_COL_REFERENCE_PRICE, fromEntity.referencePrice)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_MAIN_COL_IS_STOP_LOSS_AVAILABLE, fromEntity.isStopLossAvailable)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_MAIN_COL_STOP_LOSS, fromEntity.stopLoss)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_MAIN_COL_RISK_PIPS, fromEntity.riskPips)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_MAIN_COL_SPREAD_PIPS, fromEntity.spreadPips)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_ALERT_TITLE, fromEntity.alertTitle)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_ALERT_TEXT, fromEntity.alertText)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_MAIN_COL_WAVE_SUMMARY_TEXT, fromEntity.waveSummaryText);
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_MAPPER_MQH
