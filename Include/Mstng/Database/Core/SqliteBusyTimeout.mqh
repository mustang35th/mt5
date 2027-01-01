//+------------------------------------------------------------------+
//|                                            SqliteBusyTimeout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_BUSY_TIMEOUT_MQH
#define MSTNG_SQLITE_BUSY_TIMEOUT_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * SQLiteのロック待機時間を設定・検証する。復元値は呼び出し側で決める。
 */
class SqliteBusyTimeout {
public:
    /**
     * SQLite接続のbusy_timeoutを設定して値を確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTimeoutMilliseconds タイムアウト時間（ミリ秒）。
     * @param fromLogger ロガー。
     * @param fromOperationName SQLの操作名。省略時は待機時間をログに残す。
     * @param fromAllowLonger 指定した時間を下限として確認する場合true。
     * @return 待機時間の確認に成功した場合true。
     */
    static bool setBusyTimeout(
        const int fromDatabaseHandle,
        const int fromTimeoutMilliseconds,
        Logger &fromLogger,
        const string fromOperationName = "",
        const bool fromAllowLonger = false
    ) {
        string sql = "PRAGMA busy_timeout = ";
        sql += IntegerToString(fromTimeoutMilliseconds);

        if (fromOperationName != "") {
            if (!SqliteExecutor::executeSql(fromDatabaseHandle, sql, fromOperationName, fromLogger, __FUNCTION__)) {
                return false;
            }
        } else {
            ResetLastError();
            if (!DatabaseExecute(fromDatabaseHandle, sql)) {
                fromLogger.error(__FUNCTION__, StringFormat(
                    "DatabaseExecute failed. timeout=%d error=%d", fromTimeoutMilliseconds, GetLastError()
                ));

                return false;
            }
        }

        long actualTimeout = 0;

        if (!readBusyTimeout(
                fromDatabaseHandle,
                actualTimeout,
                fromLogger
            )) {
            return false;
        }

        if (actualTimeout == fromTimeoutMilliseconds || (fromAllowLonger && actualTimeout > fromTimeoutMilliseconds)) {
            return true;
        }

        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "busy_timeout verification failed. actual=%I64d expected=%d",
                actualTimeout,
                fromTimeoutMilliseconds
            )
        );

        return false;
    }

    /**
     * SQLite接続のbusy_timeoutを取得する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTimeoutMilliseconds 取得値の格納先。
     * @param fromLogger ロガー。
     * @return 取得に成功した場合true。
     */
    static bool readBusyTimeout(
        const int fromDatabaseHandle,
        long &fromTimeoutMilliseconds,
        Logger &fromLogger
    ) {
        fromTimeoutMilliseconds = 0;

        ResetLastError();
        int requestHandle = DatabasePrepare(
            fromDatabaseHandle,
            "PRAGMA busy_timeout"
        );

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseRead(requestHandle)) {
            int readErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabaseRead failed. error=%d", readErrorCode)
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseColumnLong(
                requestHandle,
                0,
                fromTimeoutMilliseconds
            )) {
            int columnErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "DatabaseColumnLong failed. error=%d",
                    columnErrorCode
                )
            );

            return false;
        }

        DatabaseFinalize(requestHandle);

        return true;
    }
};

#endif // MSTNG_SQLITE_BUSY_TIMEOUT_MQH
