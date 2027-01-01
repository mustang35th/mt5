//+------------------------------------------------------------------+
//|                                            SqliteTransaction.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_TRANSACTION_MQH
#define MSTNG_DATABASE_SQLITE_TRANSACTION_MQH

#include <Mstng\Database\Core\SqliteError.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * SQLiteのトランザクション操作を共通化する。保存対象のIDや処理中フラグは呼び出し元が管理する。
 */
class SqliteTransaction {
public:
    /**
     * 保存側が失敗段階を記録する場合、開始結果とエラー番号を返す。
     */
    static bool tryBegin(const int fromDatabaseHandle, int &fromErrorCode) {
        ResetLastError();
        bool success = DatabaseTransactionBegin(fromDatabaseHandle);
        fromErrorCode = GetLastError();

        return success;
    }

    /**
     * ロールバックやログ出力の前に確定結果とエラー番号を返す。
     */
    static bool tryCommit(const int fromDatabaseHandle, int &fromErrorCode) {
        ResetLastError();
        bool success = DatabaseTransactionCommit(fromDatabaseHandle);
        fromErrorCode = GetLastError();

        return success;
    }

    /**
     * トランザクションを開始する。
     */
    static bool begin(const int fromDatabaseHandle, Logger &fromLogger, const string fromMethodName) {
        int errorCode = 0;
        if (!tryBegin(fromDatabaseHandle, errorCode)) {
            fromLogger.error(fromMethodName, StringFormat("DatabaseTransactionBegin failed. error=%d", errorCode)
                + SqliteError::lockDetail(errorCode));

            return false;
        }

        return true;
    }

    /**
     * id列のある既知の移行先で、行を変更せずに書込ロックを確保する。
     * 開始失敗時は呼出元のトランザクションを取り消さない。
     */
    static bool beginMigration(const int fromDatabaseHandle, const string fromTableName,
            const string fromOperationName, Logger &fromLogger, const string fromMethodName) {
        if (!begin(fromDatabaseHandle, fromLogger, fromMethodName)) {
            return false;
        }

        string lockSql = "UPDATE " + fromTableName + " SET id = id WHERE 0";
        if (!SqliteExecutor::executeSql(fromDatabaseHandle, lockSql, fromOperationName, fromLogger, fromMethodName)) {
            rollback(fromDatabaseHandle, fromLogger, fromMethodName);

            return false;
        }

        return true;
    }

    /**
     * 保存を確定する。失敗時のロールバックとIDの復元は呼び出し元で行う。
     */
    static bool commit(const int fromDatabaseHandle, Logger &fromLogger, const string fromMethodName) {
        return commitInternal(fromDatabaseHandle, fromLogger, fromMethodName, false);
    }

    /**
     * 自ら開始した移行処理を確定する。失敗した場合はその場でロールバックする。
     */
    static bool commitMigration(const int fromDatabaseHandle, Logger &fromLogger, const string fromMethodName) {
        return commitInternal(fromDatabaseHandle, fromLogger, fromMethodName, true);
    }

    /**
     * 未確定の変更を取り消す。失敗時には呼び出し元が再試行の可否を判断する。
     */
    static bool rollback(const int fromDatabaseHandle, Logger &fromLogger, const string fromMethodName) {
        ResetLastError();
        if (!DatabaseTransactionRollback(fromDatabaseHandle)) {
            int errorCode = GetLastError();
            fromLogger.error(fromMethodName, StringFormat("DatabaseTransactionRollback failed. error=%d", errorCode)
                + SqliteError::lockDetail(errorCode));

            return false;
        }

        return true;
    }

private:
    /**
     * ロールバックによってコミット失敗時のエラーコードが上書きされないように保持する。
     */
    static bool commitInternal(
        const int fromDatabaseHandle,
        Logger &fromLogger,
        const string fromMethodName,
        const bool fromRollbackOnFailure
    ) {
        int commitErrorCode = 0;
        if (tryCommit(fromDatabaseHandle, commitErrorCode)) {
            return true;
        }

        if (fromRollbackOnFailure) {
            rollback(fromDatabaseHandle, fromLogger, fromMethodName);
        }

        fromLogger.error(fromMethodName, StringFormat("DatabaseTransactionCommit failed. error=%d", commitErrorCode)
                + SqliteError::lockDetail(commitErrorCode));

        return false;
    }
};

#endif // MSTNG_DATABASE_SQLITE_TRANSACTION_MQH
