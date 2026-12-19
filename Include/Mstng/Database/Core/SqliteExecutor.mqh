//+------------------------------------------------------------------+
//|                                               SqliteExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_EXECUTOR_MQH
#define MSTNG_DATABASE_SQLITE_EXECUTOR_MQH

#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * DAO・移行処理のSQL実行とエラー記録を共通化する。接続とリクエストは呼び出し元が管理する。
 */
class SqliteExecutor {
public:
    /**
     * 操作名と呼び出し元のログ情報を保持してSQLを直接実行する。
     */
    static bool executeSql(
        const int fromDatabaseHandle,
        const string fromSql,
        const string fromOperationName,
        Logger &fromLogger,
        const string fromMethodName
    ) {
        ResetLastError();

        if (!DatabaseExecute(fromDatabaseHandle, fromSql)) {
            fromLogger.error(
                fromMethodName,
                StringFormat(
                    "DatabaseExecute failed. operation=%s error=%d",
                    fromOperationName,
                    GetLastError()
                )
            );

            return false;
        }

        return true;
    }

    /**
     * 結果行を必要としない準備済みリクエストを実行する。
     */
    static bool executeRequest(
        Logger &fromLogger,
        const int fromRequestHandle,
        const string fromMethodName,
        const string fromOperationName
    ) {
        ResetLastError();
        bool isRead = DatabaseRead(fromRequestHandle);
        int errorCode = GetLastError();

        // 結果行のないINSERT・UPDATE・DELETEは正常終了時もNO_MORE_DATAになる。
        if (!isRead && errorCode != ERR_DATABASE_NO_MORE_DATA) {
            fromLogger.error(
                fromMethodName,
                StringFormat(
                    "DatabaseRead failed. operation=%s error=%d",
                    fromOperationName,
                    errorCode
                )
            );

            return false;
        }

        return true;
    }

    /**
     * 挿入した接続で直前の採番を取得する。再利用しない場合はリクエストを都度解放する。
     */
    static bool getLastInsertId(
        const int fromDatabaseHandle,
        long &fromInsertId,
        Logger &fromLogger,
        const string fromMethodName
    ) {
        SqliteReusableRequest request;

        return getLastInsertId(fromDatabaseHandle, fromInsertId, fromLogger, fromMethodName, request, false);
    }

    /**
     * 採番専用リクエストから正のIDを取得する。読込失敗時は再利用せず破棄する。
     */
    static bool getLastInsertId(
        const int fromDatabaseHandle,
        long &fromInsertId,
        Logger &fromLogger,
        const string fromMethodName,
        SqliteReusableRequest &fromRequest,
        const bool fromReuse
    ) {
        ResetLastError();
        int requestHandle = fromRequest.prepare(
            fromDatabaseHandle,
            "SELECT last_insert_rowid()"
        );

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                fromMethodName,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseRead(requestHandle)) {
            int readErrorCode = GetLastError();
            fromRequest.close();
            fromLogger.error(
                fromMethodName,
                StringFormat("DatabaseRead failed. error=%d", readErrorCode)
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseColumnLong(requestHandle, 0, fromInsertId)) {
            int columnErrorCode = GetLastError();
            fromRequest.close();
            fromLogger.error(
                fromMethodName,
                StringFormat("DatabaseColumnLong failed. error=%d", columnErrorCode)
            );

            return false;
        }

        fromRequest.finish(fromReuse);

        if (fromInsertId <= 0) {
            fromLogger.error(
                fromMethodName,
                StringFormat("Invalid insert id. id=%I64d", fromInsertId)
            );

            return false;
        }

        return true;
    }
};

#endif // MSTNG_DATABASE_SQLITE_EXECUTOR_MQH
