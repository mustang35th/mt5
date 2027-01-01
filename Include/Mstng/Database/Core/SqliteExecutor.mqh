//+------------------------------------------------------------------+
//|                                               SqliteExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_EXECUTOR_MQH
#define MSTNG_DATABASE_SQLITE_EXECUTOR_MQH

#include <Mstng\Database\Core\SqliteError.mqh>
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
            int errorCode = GetLastError();
            fromLogger.error(
                fromMethodName,
                StringFormat(
                    "DatabaseExecute failed. operation=%s error=%d",
                    fromOperationName,
                    errorCode
                ) + SqliteError::lockDetail(errorCode)
            );

            return false;
        }

        return true;
    }

    /**
     * バインド済みの更新SQLを実行する。正常終端も成功とし、失敗時は直後のエラーを残す。
     *
     * @param fromAllowZeroError 補正DBの既存仕様でのみ、行なし・エラー番号0も成功とする。
     */
    static bool executeDml(const int fromRequestHandle, const bool fromAllowZeroError = false) {
        ResetLastError();
        if (DatabaseRead(fromRequestHandle)) {
            return true;
        }

        int errorCode = GetLastError();

        return errorCode == ERR_DATABASE_NO_MORE_DATA || (fromAllowZeroError && errorCode == 0);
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
        if (!executeDml(fromRequestHandle)) {
            int errorCode = GetLastError();
            fromLogger.error(
                fromMethodName,
                StringFormat(
                    "DatabaseRead failed. operation=%s error=%d",
                    fromOperationName,
                    errorCode
                ) + SqliteError::lockDetail(errorCode)
            );

            return false;
        }

        return true;
    }

    /**
     * 未準備のINSERTを作成し、失敗時は呼び出し元の名前で記録する。
     */
    static int prepareInsert(SqliteReusableRequest &fromRequest, const int fromDatabaseHandle,
            const string fromSql, Logger &fromLogger, const string fromMethodName) {
        ResetLastError();
        int handle = fromRequest.prepare(fromDatabaseHandle, fromSql);
        if (handle == INVALID_HANDLE) {
            int errorCode = GetLastError();
            fromLogger.error(fromMethodName, StringFormat("DatabasePrepare failed. error=%d", errorCode)
                + SqliteError::lockDetail(errorCode));
        }

        return handle;
    }

    /**
     * バインド失敗時は途中の値を破棄し、成功時だけINSERTを実行する。
     *
     * @param fromReuse 成功後にリクエストをリセットして再利用する場合true。
     */
    static bool executeBoundInsert(SqliteReusableRequest &fromRequest, const bool fromBound,
            Logger &fromLogger, const string fromMethodName, const string fromOperationName,
            const bool fromReuse = true) {
        if (!fromBound) {
            int bindErrorCode = GetLastError();
            fromRequest.close();
            fromLogger.error(fromMethodName, StringFormat("DatabaseBind failed. error=%d", bindErrorCode));

            return false;
        }

        bool executed = executeRequest(fromLogger, fromRequest.getHandle(), fromMethodName, fromOperationName);
        fromRequest.finish(executed && fromReuse);

        return executed;
    }

    /**
     * 1回限りのRun登録を実行し、正のIDを取得できた場合だけ結果に反映する。
     */
    static bool insertRun(SqliteReusableRequest &fromRequest, const bool fromBound,
            const int fromDatabaseHandle, long &fromInsertId, Logger &fromLogger,
            const string fromMethodName, const string fromOperationName) {
        if (!executeBoundInsert(fromRequest, fromBound, fromLogger, fromMethodName, fromOperationName, false)) {
            return false;
        }

        long insertId = 0;
        if (!getLastInsertId(fromDatabaseHandle, insertId, fromLogger, "getLastInsertId")) {
            return false;
        }

        fromInsertId = insertId;

        return true;
    }

    /**
     * 同一接続で直前の更新件数を確認するSQLを返す。
     */
    static string changesSql() {
        return "SELECT changes()";
    }

    /**
     * 更新件数の取得だけを行う。0件の意味と要求の再利用は所有元が決める。
     */
    static bool readChanges(const int fromRequest, long &fromChanges, string &fromOperation) {
        fromChanges = 0;
        fromOperation = "DatabaseRead";
        ResetLastError();
        if (!DatabaseRead(fromRequest)) {
            return false;
        }

        fromOperation = "DatabaseColumnLong";
        ResetLastError();

        return DatabaseColumnLong(fromRequest, 0, fromChanges);
    }

    /**
     * 登録成功時だけ、同じ接続の採番専用リクエストで登録IDを取得する。
     */
    static bool executeBoundInsertWithId(SqliteReusableRequest &fromRequest, const bool fromBound,
            const int fromDatabaseHandle, SqliteReusableRequest &fromIdRequest, long &fromInsertId,
            Logger &fromLogger, const string fromMethodName, const string fromOperationName,
            const bool fromReuse = true) {
        if (!executeBoundInsert(fromRequest, fromBound, fromLogger, fromMethodName, fromOperationName, fromReuse)) {
            return false;
        }

        return getLastInsertId(fromDatabaseHandle, fromInsertId, fromLogger, "getLastInsertId", fromIdRequest, fromReuse);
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
                StringFormat("DatabaseRead failed. error=%d", readErrorCode) + SqliteError::lockDetail(readErrorCode)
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
