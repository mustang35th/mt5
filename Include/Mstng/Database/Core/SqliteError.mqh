//+------------------------------------------------------------------+
//|                                                  SqliteError.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_ERROR_MQH
#define MSTNG_DATABASE_SQLITE_ERROR_MQH

/**
 * 退避済みのエラー番号からロック競合を判別する。再試行の判断は呼出元に委ねる。
 */
class SqliteError {
public:
    /**
     * ファイルとテーブルを区別し、競合以外は従来のメッセージを維持する。
     */
    static string lockDetail(const int fromCode) {
        if (fromCode == ERR_DATABASE_BUSY) {
            return " conflict=BUSY";
        }

        if (fromCode == ERR_DATABASE_LOCKED) {
            return " conflict=LOCKED";
        }

        return "";
    }
};

#endif // MSTNG_DATABASE_SQLITE_ERROR_MQH
