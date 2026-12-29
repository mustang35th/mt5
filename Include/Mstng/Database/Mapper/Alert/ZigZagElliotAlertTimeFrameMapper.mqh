//+------------------------------------------------------------------+
//|                             ZigZagElliotAlertTimeFrameMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertTimeFrame.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertTimeFrameEntity.mqh>
#include <Mstng\Oscillator\PriceMovementInfo.mqh>

/** 時間足INSERTで区別するバインド列の組み合わせ数。 */
#define ZZE_ALERT_TF_BINDING_COUNT 8

/**
 * 履歴復元用SELECTの列番号。
 */
enum ZigZagElliotAlertTimeFrameReadColumn {
    ZZE_ALERT_TF_COL_ID = 0,
    ZZE_ALERT_TF_COL_ALERT_ID = 1,
    ZZE_ALERT_TF_COL_TIME_FRAME = 2,
    ZZE_ALERT_TF_COL_TIME_FRAME_TEXT = 3,
    ZZE_ALERT_TF_COL_TIME_FRAME_ORDER = 4,
    ZZE_ALERT_TF_COL_IS_CURRENT_TIME_FRAME = 5,
    ZZE_ALERT_TF_COL_IS_BUY = 6,
    ZZE_ALERT_TF_COL_BUY_SELL_LABEL = 7,
    ZZE_ALERT_TF_COL_WAVE_COUNT = 8,
    ZZE_ALERT_TF_COL_LATEST_WAVE_INDEX = 9,
    ZZE_ALERT_TF_COL_IS_WAVE_CONFIRMED = 10,
    ZZE_ALERT_TF_COL_IS_WAVE_MOTIVE = 11,
    ZZE_ALERT_TF_COL_IS_WAVE_UPTREND = 12,
    ZZE_ALERT_TF_COL_WAVE_TREND_LABEL = 13,
    ZZE_ALERT_TF_COL_PREVIOUS_LAST_ELLIOT_LABEL = 14,
    ZZE_ALERT_TF_COL_POINT_COUNT = 15,
    ZZE_ALERT_TF_COL_LATEST_ELLIOT_INDEX = 16,
    ZZE_ALERT_TF_COL_LATEST_ELLIOT_LABEL = 17,
    ZZE_ALERT_TF_COL_LATEST_SUB_ELLIOT_INDEX = 18,
    ZZE_ALERT_TF_COL_LATEST_SUB_ELLIOT_LABEL = 19,
    ZZE_ALERT_TF_COL_PREVIOUS_OPEN = 20,
    ZZE_ALERT_TF_COL_PREVIOUS_HIGH = 21,
    ZZE_ALERT_TF_COL_PREVIOUS_LOW = 22,
    ZZE_ALERT_TF_COL_PREVIOUS_CLOSE = 23,
    ZZE_ALERT_TF_COL_CURRENT_OPEN = 24,
    ZZE_ALERT_TF_COL_CURRENT_HIGH = 25,
    ZZE_ALERT_TF_COL_CURRENT_LOW = 26,
    ZZE_ALERT_TF_COL_CURRENT_CLOSE = 27,
    ZZE_ALERT_TF_COL_IS_FIBO_EXPANSION_AVAILABLE = 28,
    ZZE_ALERT_TF_COL_FE618_PRICE = 29,
    ZZE_ALERT_TF_COL_FE1000_PRICE = 30,
    ZZE_ALERT_TF_COL_FE1272_PRICE = 31,
    ZZE_ALERT_TF_COL_FE1618_PRICE = 32,
    ZZE_ALERT_TF_COL_FE2000_PRICE = 33,
    ZZE_ALERT_TF_COL_DISTANCE_TO_FE2000_PIPS = 34,
    ZZE_ALERT_TF_COL_OSCILLATOR_COUNT = 35,
    ZZE_ALERT_TF_COL_IS_OSCILLATOR_BUY = 36,
    ZZE_ALERT_TF_COL_STOCHASTIC_SHORT_COUNT = 37,
    ZZE_ALERT_TF_COL_STOCHASTIC_MIDDLE_COUNT = 38,
    ZZE_ALERT_TF_COL_STOCHASTIC_LONG_COUNT = 39,
    ZZE_ALERT_TF_COL_GMMA_TREND_COUNT = 40,
    ZZE_ALERT_TF_COL_GMMA_CROSS_COUNT = 41,
    ZZE_ALERT_TF_COL_EMA200_SHIFT1 = 42,
    ZZE_ALERT_TF_COL_IS_EMA200_BUY = 43,
    ZZE_ALERT_TF_COL_IS_EMA200_SELL = 44,
    ZZE_ALERT_TF_COL_IS_PRICE_MOVEMENT_VALID = 45,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_LEVEL = 46,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_AVERAGE_RANGE_PIPS = 47,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_REFERENCE_ATR_PIPS = 48,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_ACTIVITY_RATIO = 49,
    ZZE_ALERT_TF_COL_IS_PRICE_MOVEMENT_SPREAD_VALID = 50,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_RANGE_SPREAD_RATIO = 51,
    ZZE_ALERT_TF_COL_PRICE_MOVEMENT_REFERENCE_BAR_TIME = 52,
    ZZE_ALERT_TF_COL_PARENT_INFO_STATUS = 53,
    ZZE_ALERT_TF_COL_PARENT_WAVE_INDEX = 54,
    ZZE_ALERT_TF_COL_PARENT_WAVE_LABEL = 55,
    ZZE_ALERT_TF_COL_PARENT_IS_UPTREND = 56,
    ZZE_ALERT_TF_COL_PARENT_PIPS_DIFF = 57,
    ZZE_ALERT_TF_COL_PARENT_RATIO_STATUS = 58,
    ZZE_ALERT_TF_COL_PARENT_RATIO_TYPE = 59,
    ZZE_ALERT_TF_COL_PARENT_RATIO = 60,
    ZZE_ALERT_TF_COL_PARENT_START_TIME = 61,
    ZZE_ALERT_TF_COL_PARENT_END_TIME = 62,
    ZZE_ALERT_TF_COL_PARENT_START_RATE = 63,
    ZZE_ALERT_TF_COL_PARENT_END_RATE = 64
};

/**
 * 通常・補正後のアラート時間足情報の保存列・バインドと履歴表示用の読込列・復元を管理する。
 * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。
 */
class ZigZagElliotAlertTimeFrameMapper {
public:
    /**
     * INSERTのバインド順に保存列を返す。
     */
    static string getInsertColumns() {
        string columns = "alert_id, time_frame, time_frame_text, time_frame_order, is_current_time_frame, is_buy";
        columns += ", buy_sell_label, wave_count, latest_wave_index, is_wave_confirmed, is_wave_motive";
        columns += ", is_wave_uptrend, wave_trend_label, previous_last_elliot_label, point_count";
        columns += ", latest_elliot_index, latest_elliot_label, latest_sub_elliot_index";
        columns += ", latest_sub_elliot_label, previous_open, previous_high, previous_low, previous_close";
        columns += ", current_open, current_high, current_low, current_close, is_fibo_expansion_available";
        columns += ", fe618_price, fe1000_price, fe1272_price, fe1618_price, fe2000_price";
        columns += ", distance_to_fe2000_pips, oscillator_count, is_oscillator_buy, stochastic_main_order";
        columns += ", stochastic_main_order_text, stochastic_main_direction_text, stochastic_short_count";
        columns += ", stochastic_short_main, stochastic_short_signal, stochastic_middle_count";
        columns += ", stochastic_middle_main, stochastic_middle_signal, stochastic_long_count";
        columns += ", stochastic_long_main, stochastic_long_signal, gmma_trend_count, gmma_cross_count, ema30";
        columns += ", ema60, ema30_ema60_diff_pips, atr14_pips, is_price_movement_valid, price_movement_level";
        columns += ", price_movement_average_range_pips, price_movement_reference_atr_pips";
        columns += ", price_movement_activity_ratio, is_price_movement_spread_valid";
        columns += ", price_movement_range_spread_ratio, price_movement_reference_bar_time, ema200_close1";
        columns += ", ema200_shift1, ema200_compare, ema200_slope_pips, ema200_close_diff_pips";
        columns += ", ema200_close_position, ema200_slope_direction, ema200_up_count, ema200_down_count";
        columns += ", ema200_trend_count, is_ema200_buy, is_ema200_sell, raw_csv_text, created_at";
        columns += ", created_at_text, parent_info_status, parent_wave_index, parent_wave_label";
        columns += ", parent_is_uptrend, parent_pips_diff, parent_ratio_status, parent_ratio_type";
        columns += ", parent_ratio, parent_start_time, parent_end_time, parent_start_rate, parent_end_rate";

        return columns;
    }

    /**
     * NULLのまま残す列の組み合わせからINSERTの再利用先を決める。
     */
    static int bindingSlot(const ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        int slot = 0;
        if (fromEntity.parentInfoStatus == "AVAILABLE") {
            slot += 1;
        }
        if (fromEntity.parentRatioType != "") {
            slot += 2;
        }
        if (fromEntity.parentRatioStatus == "AVAILABLE") {
            slot += 4;
        }

        return slot;
    }

    /**
     * 保存列と同じ順にバインドする。
     */
    static bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotAlertTimeFrameEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = true;

        // 同じバインド列の組み合わせで再利用し、未設定の列はSQL NULLのまま残す。
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.alertId)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrame)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameOrder)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isCurrentTimeFrame)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isBuy);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.buySellLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.waveCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.latestWaveIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveConfirmed)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveMotive)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveUptrend);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.waveTrendLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.previousLastElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.pointCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.latestElliotIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.latestElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.latestSubElliotIndex);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.latestSubElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.previousOpen)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.previousHigh)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.previousLow)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.previousClose)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentOpen);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currentHigh)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentLow)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.currentClose)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isFiboExpansionAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fe618Price)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fe1000Price);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe1272Price)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fe1618Price)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fe2000Price)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.distanceToFe2000Pips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.oscillatorCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isOscillatorBuy);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainOrder)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainOrderText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainDirectionText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortMain)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortSignal);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleMain)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleSignal)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongMain)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongSignal);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaTrendCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaCrossCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema30)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema60)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema30Ema60DiffPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.atr14Pips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementValid)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementLevel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementAverageRangePips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceAtrPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementActivityRatio)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementSpreadValid);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementRangeSpreadRatio)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceBarTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Close1)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Shift1)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Compare)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200SlopePips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200CloseDiffPips)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200ClosePosition)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200SlopeDirection)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200UpCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200DownCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200TrendCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Buy)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Sell)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.rawCsvText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentInfoStatus);
        }
        if (isBound && fromEntity.parentInfoStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentIsUptrend)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentPipsDiff);
        } else {
            index += 4;
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioStatus);
        }
        if (isBound && fromEntity.parentRatioType != "") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioType);
        } else {
            index += 1;
        }
        if (isBound && fromEntity.parentRatioStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatio);
        } else {
            index += 1;
        }
        if (isBound && fromEntity.parentInfoStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartRate)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndRate);
        } else {
            index += 4;
        }

        return isBound && index == 89;
    }

    /**
     * 旧DBで一括確認する値動き列を返す。
     */
    static string getPriceMovementColumns() {
        return "is_price_movement_valid,price_movement_level,price_movement_average_range_pips"
            + ",price_movement_reference_atr_pips,price_movement_activity_ratio"
            + ",is_price_movement_spread_valid,price_movement_range_spread_ratio"
            + ",price_movement_reference_bar_time";
    }

    /**
     * 履歴の読取列を固定順で取得する。
     */
    static string getSelectColumns() {
        return "id,alert_id,time_frame,time_frame_text,time_frame_order,is_current_time_frame,is_buy"
            + ",buy_sell_label,wave_count,latest_wave_index,is_wave_confirmed,is_wave_motive"
            + ",is_wave_uptrend,wave_trend_label,previous_last_elliot_label,point_count"
            + ",latest_elliot_index,latest_elliot_label,latest_sub_elliot_index,latest_sub_elliot_label"
            + ",previous_open,previous_high,previous_low,previous_close,current_open,current_high"
            + ",current_low,current_close,is_fibo_expansion_available,fe618_price,fe1000_price"
            + ",fe1272_price,fe1618_price,fe2000_price,distance_to_fe2000_pips,oscillator_count"
            + ",is_oscillator_buy,stochastic_short_count,stochastic_middle_count,stochastic_long_count"
            + ",gmma_trend_count,gmma_cross_count,ema200_shift1,is_ema200_buy,is_ema200_sell"
            + ",is_price_movement_valid,price_movement_level,price_movement_average_range_pips"
            + ",price_movement_reference_atr_pips,price_movement_activity_ratio"
            + ",is_price_movement_spread_valid,price_movement_range_spread_ratio"
            + ",price_movement_reference_bar_time,parent_info_status,parent_wave_index,parent_wave_label"
            + ",parent_is_uptrend,parent_pips_diff,parent_ratio_status,parent_ratio_type,parent_ratio"
            + ",parent_start_time,parent_end_time,parent_start_rate,parent_end_rate";
    }

    /**
     * 必須列の型と値を確認して履歴を復元する。
     */
    static bool readEntity(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        ZeroMemory(fromEntity);

        bool isTimeFrameValid = SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_TF_COL_ID, fromEntity.id)
            && SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_TF_COL_ALERT_ID, fromEntity.alertId)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_TIME_FRAME, fromEntity.timeFrame)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_TIME_FRAME_TEXT, fromEntity.timeFrameText)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_TIME_FRAME_ORDER, fromEntity.timeFrameOrder)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_CURRENT_TIME_FRAME, fromEntity.isCurrentTimeFrame)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_BUY, fromEntity.isBuy)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_BUY_SELL_LABEL, fromEntity.buySellLabel)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_WAVE_COUNT, fromEntity.waveCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_LATEST_WAVE_INDEX, fromEntity.latestWaveIndex)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_WAVE_CONFIRMED, fromEntity.isWaveConfirmed)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_WAVE_MOTIVE, fromEntity.isWaveMotive)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_WAVE_UPTREND, fromEntity.isWaveUptrend)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_WAVE_TREND_LABEL, fromEntity.waveTrendLabel)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_PREVIOUS_LAST_ELLIOT_LABEL, fromEntity.previousLastElliotLabel)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_POINT_COUNT, fromEntity.pointCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_LATEST_ELLIOT_INDEX, fromEntity.latestElliotIndex)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_LATEST_ELLIOT_LABEL, fromEntity.latestElliotLabel)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_LATEST_SUB_ELLIOT_INDEX, fromEntity.latestSubElliotIndex)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_LATEST_SUB_ELLIOT_LABEL, fromEntity.latestSubElliotLabel)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PREVIOUS_OPEN, fromEntity.previousOpen)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PREVIOUS_HIGH, fromEntity.previousHigh)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PREVIOUS_LOW, fromEntity.previousLow)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PREVIOUS_CLOSE, fromEntity.previousClose)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_CURRENT_OPEN, fromEntity.currentOpen)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_CURRENT_HIGH, fromEntity.currentHigh)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_CURRENT_LOW, fromEntity.currentLow)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_CURRENT_CLOSE, fromEntity.currentClose)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_FIBO_EXPANSION_AVAILABLE, fromEntity.isFiboExpansionAvailable)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_FE618_PRICE, fromEntity.fe618Price)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_FE1000_PRICE, fromEntity.fe1000Price)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_FE1272_PRICE, fromEntity.fe1272Price)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_FE1618_PRICE, fromEntity.fe1618Price)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_FE2000_PRICE, fromEntity.fe2000Price)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_DISTANCE_TO_FE2000_PIPS, fromEntity.distanceToFe2000Pips)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_OSCILLATOR_COUNT, fromEntity.oscillatorCount)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_OSCILLATOR_BUY, fromEntity.isOscillatorBuy)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_STOCHASTIC_SHORT_COUNT, fromEntity.stochasticShortCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_STOCHASTIC_MIDDLE_COUNT, fromEntity.stochasticMiddleCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_STOCHASTIC_LONG_COUNT, fromEntity.stochasticLongCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_GMMA_TREND_COUNT, fromEntity.gmmaTrendCount)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_GMMA_CROSS_COUNT, fromEntity.gmmaCrossCount)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_EMA200_SHIFT1, fromEntity.ema200Shift1)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_EMA200_BUY, fromEntity.isEma200Buy)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_EMA200_SELL, fromEntity.isEma200Sell);
        if (!isTimeFrameValid) {
            return false;
        }

        readPriceMovement(fromRequest, fromEntity);
        readParentWave(fromRequest, fromEntity);

        return true;
    }

private:
    /**
     * 保存した親波だけを復元する。旧行のNULLは未記録とし、不正な親情報は他の列に影響させない。
     */
    static void readParentWave(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        string status = "";
        if (!SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_INFO_STATUS, status)) {
            return;
        }

        if (status == "NOT_APPLICABLE" || status == "UNAVAILABLE") {
            fromEntity.parentInfoStatus = status;

            return;
        }

        fromEntity.parentInfoStatus = "UNAVAILABLE";
        if (status != "AVAILABLE" || fromEntity.latestSubElliotLabel == ""
                || !SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_WAVE_INDEX, fromEntity.parentWaveIndex)
                || fromEntity.parentWaveIndex < 1 || fromEntity.parentWaveIndex != fromEntity.latestElliotIndex
                || !SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_WAVE_LABEL, fromEntity.parentWaveLabel) || fromEntity.parentWaveLabel == ""
                || !SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_IS_UPTREND, fromEntity.parentIsUptrend)
                || fromEntity.parentIsUptrend < -1 || fromEntity.parentIsUptrend > 1
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_PIPS_DIFF, fromEntity.parentPipsDiff) || fromEntity.parentPipsDiff < 0.0
                || !SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_START_TIME, fromEntity.parentStartTime) || fromEntity.parentStartTime <= 0
                || !SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_END_TIME, fromEntity.parentEndTime)
                || fromEntity.parentEndTime <= fromEntity.parentStartTime
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_START_RATE, fromEntity.parentStartRate) || fromEntity.parentStartRate <= 0.0
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_END_RATE, fromEntity.parentEndRate) || fromEntity.parentEndRate <= 0.0) {
            return;
        }

        fromEntity.parentInfoStatus = "AVAILABLE";
        if (fromEntity.parentWaveIndex == 1) {
            fromEntity.parentRatioStatus = "NOT_APPLICABLE";

            return;
        }

        // 比率の基準区間がない場合でも親波自体の値幅は表示できる。
        fromEntity.parentRatioStatus = "UNAVAILABLE";
        string expectedType = "FE";
        if (fromEntity.parentWaveIndex % 2 == 0) {
            expectedType = "F";
        }

        string ratioStatus = "";
        if (SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_RATIO_STATUS, ratioStatus) && ratioStatus == "AVAILABLE"
                && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_RATIO_TYPE, fromEntity.parentRatioType)
                && fromEntity.parentRatioType == expectedType
                && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PARENT_RATIO, fromEntity.parentRatio) && fromEntity.parentRatio >= 0.0) {
            fromEntity.parentRatioStatus = "AVAILABLE";
        }
    }

    /**
     * 初期化済みTimeFrameへ有効な値動きだけを復元する。
     * 値動きの未保存・不正値で既存の波動履歴を破棄しない。
     *
     * @param fromRequest 時間足別SELECTのリクエスト。
     * @param fromEntity 値動きが未知状態に初期化された時間足別分析。
     */
    static void readPriceMovement(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        int isValid = 0;
        int level = 0;
        double averageRangePips = 0.0;
        double referenceAtrPips = 0.0;
        double activityRatio = 0.0;
        long referenceBarTime = 0;
        if (!SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_PRICE_MOVEMENT_VALID, isValid) || isValid != 1
                || !SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_LEVEL, level)
                || level < PRICE_MOVEMENT_CALM || level > PRICE_MOVEMENT_ACTIVE
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_AVERAGE_RANGE_PIPS, averageRangePips)
                || averageRangePips < 0.0 || averageRangePips == EMPTY_VALUE
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_REFERENCE_ATR_PIPS, referenceAtrPips)
                || referenceAtrPips <= 0.0 || referenceAtrPips == EMPTY_VALUE
                || !SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_ACTIVITY_RATIO, activityRatio)
                || activityRatio < 0.0 || activityRatio == EMPTY_VALUE
                || !SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_REFERENCE_BAR_TIME, referenceBarTime) || referenceBarTime <= 0) {
            return;
        }

        fromEntity.isPriceMovementValid = 1;
        fromEntity.priceMovementLevel = level;
        fromEntity.priceMovementAverageRangePips = averageRangePips;
        fromEntity.priceMovementReferenceAtrPips = referenceAtrPips;
        fromEntity.priceMovementActivityRatio = activityRatio;
        fromEntity.priceMovementReferenceBarTime = referenceBarTime;

        // スプレッド比較の取得可否は、値幅とATRの判定結果から独立して扱う。
        int isSpreadValid = 0;
        double rangeSpreadRatio = 0.0;
        if (SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_TF_COL_IS_PRICE_MOVEMENT_SPREAD_VALID, isSpreadValid) && isSpreadValid == 1
                && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_TF_COL_PRICE_MOVEMENT_RANGE_SPREAD_RATIO, rangeSpreadRatio)
                && rangeSpreadRatio >= 0.0 && rangeSpreadRatio != EMPTY_VALUE) {
            fromEntity.isPriceMovementSpreadValid = 1;
            fromEntity.priceMovementRangeSpreadRatio = rangeSpreadRatio;
        }
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_MAPPER_MQH
