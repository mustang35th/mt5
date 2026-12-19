//+------------------------------------------------------------------+
//|                                 ZigZagElliotAlertPointMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertPoint.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_POINT_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_POINT_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertPointEntity.mqh>

/**
 * 履歴復元用SELECTの列番号。
 */
enum ZigZagElliotAlertPointReadColumn {
    ZZE_ALERT_POINT_COL_ID = 0,
    ZZE_ALERT_POINT_COL_ALERT_TIMEFRAME_ID = 1,
    ZZE_ALERT_POINT_COL_POINT_ORDER = 2,
    ZZE_ALERT_POINT_COL_IS_LATEST = 3,
    ZZE_ALERT_POINT_COL_IS_SIGNAL_REFERENCE = 4,
    ZZE_ALERT_POINT_COL_RATE = 5,
    ZZE_ALERT_POINT_COL_BAR_INDEX = 6,
    ZZE_ALERT_POINT_COL_BAR_TIME = 7,
    ZZE_ALERT_POINT_COL_BAR_TIME_TEXT = 8,
    ZZE_ALERT_POINT_COL_IS_BAR_TIME_NEXT_AVAILABLE = 9,
    ZZE_ALERT_POINT_COL_BAR_TIME_NEXT = 10,
    ZZE_ALERT_POINT_COL_WAVE_BARS_FROM_START = 11,
    ZZE_ALERT_POINT_COL_IS_PEAK = 12,
    ZZE_ALERT_POINT_COL_IS_ADDED_POINT = 13,
    ZZE_ALERT_POINT_COL_PIPS_DIFF = 14,
    ZZE_ALERT_POINT_COL_IS_FIBONACCI_AVAILABLE = 15,
    ZZE_ALERT_POINT_COL_FIBONACCI_PERCENT = 16,
    ZZE_ALERT_POINT_COL_IS_FIBONACCI_EXPANSION_AVAILABLE = 17,
    ZZE_ALERT_POINT_COL_FIBONACCI_EXPANSION_PERCENT = 18,
    ZZE_ALERT_POINT_COL_IS_ELLIOT_ALPHABET = 19,
    ZZE_ALERT_POINT_COL_ELLIOT_INDEX = 20,
    ZZE_ALERT_POINT_COL_ELLIOT_LABEL = 21,
    ZZE_ALERT_POINT_COL_IS_SUB_ELLIOT_AVAILABLE = 22,
    ZZE_ALERT_POINT_COL_SUB_ELLIOT_INDEX = 23,
    ZZE_ALERT_POINT_COL_SUB_ELLIOT_LABEL = 24,
    ZZE_ALERT_POINT_COL_IS_ORIGINAL_ELLIOT_AVAILABLE = 25,
    ZZE_ALERT_POINT_COL_ORG_ELLIOT_INDEX = 26,
    ZZE_ALERT_POINT_COL_ORG_ELLIOT_LABEL = 27,
    ZZE_ALERT_POINT_COL_IS_CORRECT = 28
};

/**
 * 通常・補正後のアラートポイントの保存列・バインドと履歴表示用の読込列・復元を管理する。
 * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。
 */
class ZigZagElliotAlertPointMapper {
public:
    /**
     * INSERTのバインド順に保存列を返す。
     */
    static string getInsertColumns() {
        string columns = "alert_timeframe_id, point_order, is_latest, is_signal_reference, rate, bar_index, bar_time";
        columns += ", bar_time_text, is_bar_time_next_available, bar_time_next, bar_time_next_text";
        columns += ", wave_bars_from_start, is_peak, is_added_point, pips_diff, is_fibonacci_available";
        columns += ", fibonacci_percent, fibo_depth_zone, fibo_depth_zone_label";
        columns += ", is_fibonacci_expansion_available, fibonacci_expansion_percent, is_elliot_alphabet";
        columns += ", elliot_index, elliot_label, is_sub_elliot_available, sub_elliot_index, sub_elliot_label";
        columns += ", is_original_elliot_available, org_elliot_index, org_elliot_label, is_correct, created_at";
        columns += ", created_at_text";

        return columns;
    }

    /**
     * 保存列と同じ順にバインドする。
     */
    static bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotAlertPointEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = true;
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.alertTimeFrameId)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.pointOrder)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isLatest)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isSignalReference)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.rate)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.barIndex);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.barTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.barTimeText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isBarTimeNextAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.barTimeNext)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.barTimeNextText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.waveBarsFromStart);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isPeak)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isAddedPoint)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.pipsDiff)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isFibonacciAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fibonacciPercent)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fiboDepthZone);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fiboDepthZoneLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isFibonacciExpansionAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.fibonacciExpansionPercent)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isElliotAlphabet)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.elliotIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.elliotLabel);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isSubElliotAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.subElliotIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.subElliotLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.isOriginalElliotAvailable)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.orgElliotIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.orgElliotLabel);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isCorrect)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText);
        }

        return isBound && index == 33;
    }

    /**
     * 履歴の読取列を固定順で取得する。
     */
    static string getSelectColumns() {
        return "id,alert_timeframe_id,point_order,is_latest,is_signal_reference,rate,bar_index,bar_time"
            + ",bar_time_text,is_bar_time_next_available,bar_time_next,wave_bars_from_start,is_peak"
            + ",is_added_point,pips_diff,is_fibonacci_available,fibonacci_percent"
            + ",is_fibonacci_expansion_available,fibonacci_expansion_percent,is_elliot_alphabet"
            + ",elliot_index,elliot_label,is_sub_elliot_available,sub_elliot_index,sub_elliot_label"
            + ",is_original_elliot_available,org_elliot_index,org_elliot_label,is_correct";
    }

    /**
     * 必須列の型と値を確認して履歴を復元する。
     */
    static bool readEntity(const int fromRequest, ZigZagElliotAlertPointEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_POINT_COL_ID, fromEntity.id)
            && SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_POINT_COL_ALERT_TIMEFRAME_ID, fromEntity.alertTimeFrameId)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_POINT_ORDER, fromEntity.pointOrder)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_LATEST, fromEntity.isLatest)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_SIGNAL_REFERENCE, fromEntity.isSignalReference)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_POINT_COL_RATE, fromEntity.rate)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_BAR_INDEX, fromEntity.barIndex)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_POINT_COL_BAR_TIME, fromEntity.barTime)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_POINT_COL_BAR_TIME_TEXT, fromEntity.barTimeText)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_BAR_TIME_NEXT_AVAILABLE, fromEntity.isBarTimeNextAvailable)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_POINT_COL_BAR_TIME_NEXT, fromEntity.barTimeNext)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_WAVE_BARS_FROM_START, fromEntity.waveBarsFromStart)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_PEAK, fromEntity.isPeak)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_ADDED_POINT, fromEntity.isAddedPoint)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_POINT_COL_PIPS_DIFF, fromEntity.pipsDiff)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_FIBONACCI_AVAILABLE, fromEntity.isFibonacciAvailable)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_POINT_COL_FIBONACCI_PERCENT, fromEntity.fibonacciPercent)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_FIBONACCI_EXPANSION_AVAILABLE, fromEntity.isFibonacciExpansionAvailable)
            && SqliteColumnReader::readDoubleValue(fromRequest, ZZE_ALERT_POINT_COL_FIBONACCI_EXPANSION_PERCENT, fromEntity.fibonacciExpansionPercent)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_ELLIOT_ALPHABET, fromEntity.isElliotAlphabet)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_ELLIOT_INDEX, fromEntity.elliotIndex)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_POINT_COL_ELLIOT_LABEL, fromEntity.elliotLabel)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_SUB_ELLIOT_AVAILABLE, fromEntity.isSubElliotAvailable)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_SUB_ELLIOT_INDEX, fromEntity.subElliotIndex)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_POINT_COL_SUB_ELLIOT_LABEL, fromEntity.subElliotLabel)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_ORIGINAL_ELLIOT_AVAILABLE, fromEntity.isOriginalElliotAvailable)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_POINT_COL_ORG_ELLIOT_INDEX, fromEntity.orgElliotIndex)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_POINT_COL_ORG_ELLIOT_LABEL, fromEntity.orgElliotLabel)
            && SqliteColumnReader::readFlag(fromRequest, ZZE_ALERT_POINT_COL_IS_CORRECT, fromEntity.isCorrect);
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_POINT_MAPPER_MQH
