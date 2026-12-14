//+------------------------------------------------------------------+
//|                                    M5ObservationColumnReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_COLUMN_READER_MQH
#define MSTNG_M5_OBSERVATION_COLUMN_READER_MQH

/**
 * 保存M5観測のSQLite列を型と許容範囲を確認して読み取る。
 * 任意列のNULLと、記録されたゼロや負数を区別する。
 */
class M5ObservationColumnReader {
public:
    /**
     * SQLite INTEGERを型変換せず取得する。
     */
    static bool readLongValue(const int fromRequest, const int fromColumn, long &fromValue) {
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_INTEGER
            && DatabaseColumnLong(fromRequest, fromColumn, fromValue);
    }

    /**
     * 保存フラグの0・1だけを許可する。
     */
    static bool readFlag(const int fromRequest, const int fromColumn, int &fromValue) {
        long value = 0;
        if (!readLongValue(fromRequest, fromColumn, value) || (value != 0 && value != 1)) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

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
     * 任意の符号付き整数の有無を分離し、未記録と保存済みのゼロ・負数を区別する。
     */
    static bool readOptionalSignedInteger(const int fromRequest, const int fromColumn, int &fromValue,
            bool &fromHasValue) {
        fromValue = 0;
        fromHasValue = false;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        long value = 0;
        if (!readLongValue(fromRequest, fromColumn, value) || value < INT_MIN || value > INT_MAX) {
            return false;
        }

        fromValue = (int)value;
        fromHasValue = true;

        return true;
    }

    /**
     * 保存された非負の日時を取得する。
     */
    static bool readTimeValue(const int fromRequest, const int fromColumn, datetime &fromValue) {
        long value = 0;
        if (!readLongValue(fromRequest, fromColumn, value) || value < 0) {
            return false;
        }

        fromValue = (datetime)value;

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

    /**
     * 保存された有限数だけを取得する。
     */
    static bool readDoubleValue(const int fromRequest, const int fromColumn, double &fromValue) {
        ENUM_DATABASE_FIELD_TYPE fieldType = DatabaseColumnType(fromRequest, fromColumn);

        return (fieldType == DATABASE_FIELD_TYPE_INTEGER || fieldType == DATABASE_FIELD_TYPE_FLOAT)
            && DatabaseColumnDouble(fromRequest, fromColumn, fromValue) && MathIsValidNumber(fromValue);
    }

    /**
     * 任意数値の有無を分離し、未記録と保存済みのゼロを区別する。
     */
    static bool readOptionalDouble(const int fromRequest, const int fromColumn, double &fromValue,
            bool &fromHasValue) {
        fromValue = 0.0;
        fromHasValue = false;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        if (!readDoubleValue(fromRequest, fromColumn, fromValue)) {
            return false;
        }

        fromHasValue = true;

        return true;
    }

    /**
     * SQLite TEXTを型変換せず取得する。
     */
    static bool readTextValue(const int fromRequest, const int fromColumn, string &fromValue) {
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_TEXT
            && DatabaseColumnText(fromRequest, fromColumn, fromValue);
    }
};

#endif // MSTNG_M5_OBSERVATION_COLUMN_READER_MQH
