//+------------------------------------------------------------------+
//|                                        SqliteConnectionCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_CONNECTION_CHECK_MQH
#define MSTNG_DATABASE_SQLITE_CONNECTION_CHECK_MQH

#include <Mstng\Database\Core\SqlitePragma.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * SQLite接続ハンドルの確認と、保存前の外部キー制約の有効化・検証を行う。
 */
class SqliteConnectionCheck {
public:
    /**
     * 無効なハンドルの場合は呼び出し元のメッセージを記録する。
     */
    static bool isDatabaseReady(
        const int fromDatabaseHandle,
        Logger &fromLogger,
        const string fromMethodName,
        const string fromMessage = "databaseHandle is INVALID_HANDLE."
    ) {
        if (fromDatabaseHandle != INVALID_HANDLE) {
            return true;
        }

        fromLogger.error(fromMethodName, fromMessage);

        return false;
    }

    /**
     * 外部キー制約を有効にし、同じ接続から設定値を読み返して確認する。
     */
    static bool enableForeignKeys(const int fromDatabaseHandle, Logger &fromLogger, const string fromMethodName) {
        ResetLastError();

        if (!DatabaseExecute(fromDatabaseHandle, "PRAGMA foreign_keys = ON")) {
            fromLogger.error(
                fromMethodName,
                StringFormat("DatabaseExecute failed. error=%d", GetLastError())
            );

            return false;
        }

        long isEnabled = 0;
        if (!SqlitePragma::readChecked(fromDatabaseHandle, "PRAGMA foreign_keys", isEnabled,
                fromLogger, fromMethodName)) {
            return false;
        }

        if (isEnabled != 1) {
            fromLogger.error(fromMethodName, "foreign key setting is disabled.");

            return false;
        }

        return true;
    }
};

#endif // MSTNG_DATABASE_SQLITE_CONNECTION_CHECK_MQH
