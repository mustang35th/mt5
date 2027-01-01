//+------------------------------------------------------------------+
//|                                                 SqlitePragma.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_PRAGMA_MQH
#define MSTNG_DATABASE_SQLITE_PRAGMA_MQH

#include <Mstng\Database\Core\SqliteError.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 整数を返す固定のPRAGMAを読み取る。取得失敗と有効な0を区別する。
 */
class SqlitePragma {
public:
    /**
     * 更新番号など、読めない場合に呼び出し側で再取得する設定を読む。
     */
    static bool read(const int fromHandle, const string fromSql, long &fromValue) {
        string operation = "";
        int errorCode = 0;

        return readValue(fromHandle, fromSql, fromValue, operation, errorCode);
    }

    /**
     * 設定確認に失敗した操作と解放前のエラー番号を記録する。
     */
    static bool readChecked(const int fromHandle, const string fromSql, long &fromValue,
            Logger &fromLogger, const string fromMethod) {
        string operation = "";
        int errorCode = 0;
        if (!readValue(fromHandle, fromSql, fromValue, operation, errorCode)) {
            fromLogger.error(fromMethod, StringFormat("%s failed. error=%d", operation, errorCode)
                + SqliteError::lockDetail(errorCode));

            return false;
        }

        return true;
    }

private:
    /**
     * 整数の読取が完了した場合だけ値を返し、準備済み要求を必ず解放する。
     */
    static bool readValue(const int fromHandle, const string fromSql, long &fromValue,
            string &fromOperation, int &fromErrorCode) {
        fromValue = 0;
        fromOperation = "DatabasePrepare";
        ResetLastError();
        int request = DatabasePrepare(fromHandle, fromSql);
        if (request == INVALID_HANDLE) {
            fromErrorCode = GetLastError();

            return false;
        }

        long value = 0;
        fromOperation = "DatabaseRead";
        ResetLastError();
        bool success = DatabaseRead(request);
        if (success) {
            fromOperation = "DatabaseColumnLong";
            ResetLastError();
            success = DatabaseColumnType(request, 0) == DATABASE_FIELD_TYPE_INTEGER
                && DatabaseColumnLong(request, 0, value);
        }

        fromErrorCode = GetLastError();
        DatabaseFinalize(request);
        if (success) {
            fromValue = value;
        }

        return success;
    }
};

#endif // MSTNG_DATABASE_SQLITE_PRAGMA_MQH
