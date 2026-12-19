//+------------------------------------------------------------------+
//|                                    M5ObservationColumnReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_COLUMN_READER_MQH
#define MSTNG_M5_OBSERVATION_COLUMN_READER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>

/**
 * 共通の型検証に加え、保存M5観測の未記録フラグ・番号を-1、未記録日時を0として扱う。
 */
class M5ObservationColumnReader : public SqliteColumnReader {
public:
    /**
     * 未記録フラグを-1とし、記録がある場合は0・1だけを取得する。
     */
    static bool readOptionalFlag(const int fromRequest, const int fromColumn, int &fromValue) {
        fromValue = -1;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return readFlag(fromRequest, fromColumn, fromValue);
    }

    /**
     * 未記録番号を-1とし、記録がある場合は型変換せず非負の整数を取得する。
     */
    static bool readOptionalInteger(const int fromRequest, const int fromColumn, const int fromMaximum,
            int &fromValue) {
        fromValue = -1;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        long value = 0;
        if (!readLongValue(fromRequest, fromColumn, value) || value < 0 || value > fromMaximum) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

    /**
     * 未記録日時を0のまま残す。
     */
    static bool readOptionalTime(const int fromRequest, const int fromColumn, datetime &fromValue) {
        fromValue = 0;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return readTimeValue(fromRequest, fromColumn, fromValue);
    }
};

#endif // MSTNG_M5_OBSERVATION_COLUMN_READER_MQH
