//+------------------------------------------------------------------+
//|                                  ZigZagElliotColumnMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_COLUMN_MIGRATION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_COLUMN_MIGRATION_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * アラート・観測の既知のテーブルと列だけを対象にする。
 * トランザクションと移行順序は呼び出し側が管理する。
 */
class ZigZagElliotColumnMigration {
public:
    /**
     * 列の検査に成功した場合のみ存在有無を利用できる。SQLの終端とエラーを区別する。
     */
    static bool hasColumn(const int fromDatabaseHandle, const string fromTableName, const string fromColumnName,
            bool &fromHasColumn, Logger &fromLogger, const bool fromLogTable = false) {
        fromHasColumn = false;
        string context = "";
        if (fromLogTable) {
            context = " table=" + fromTableName;
        }

        ResetLastError();
        int request = DatabasePrepare(fromDatabaseHandle, "PRAGMA table_info(" + fromTableName + ")");
        if (request == INVALID_HANDLE) {
            fromLogger.error(__FUNCTION__, StringFormat("DatabasePrepare failed.%s error=%d", context, GetLastError()));

            return false;
        }

        bool success = true;
        while (true) {
            ResetLastError();
            if (!DatabaseRead(request)) {
                int readError = GetLastError();
                if (readError != ERR_DATABASE_NO_MORE_DATA) {
                    fromLogger.error(__FUNCTION__, StringFormat("DatabaseRead failed.%s error=%d", context, readError));
                    success = false;
                }
                break;
            }

            string columnName = "";
            ResetLastError();
            if (!DatabaseColumnText(request, 1, columnName)) {
                int columnError = GetLastError();
                fromLogger.error(__FUNCTION__, StringFormat("DatabaseColumnText failed.%s error=%d", context, columnError));
                success = false;
                break;
            }

            if (columnName == fromColumnName) {
                fromHasColumn = true;
                break;
            }
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 不足する列だけを追加し、ALTER失敗時は他接続による追加済みかどうかを再確認する。
     */
    static bool ensureColumn(
        const int fromDatabaseHandle,
        const string fromTableName,
        const string fromColumnName,
        const string fromColumnDefinition,
        const string fromLogLabel,
        Logger &fromLogger
    ) {
        bool hasColumnValue = false;

        if (!hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnValue,
                fromLogger)) {
            return false;
        }

        if (hasColumnValue) {
            return true;
        }

        string sql = "ALTER TABLE " + fromTableName + " ADD COLUMN ";
        sql += fromColumnName + " " + fromColumnDefinition;
        ResetLastError();

        if (DatabaseExecute(fromDatabaseHandle, sql)) {
            fromLogger.info(
                __FUNCTION__,
                fromLogLabel + " column added. table=" + fromTableName
                    + " column=" + fromColumnName
            );

            return true;
        }

        int alterErrorCode = GetLastError();
        bool hasColumnAfterFailure = false;

        if (hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnAfterFailure,
                fromLogger) && hasColumnAfterFailure) {
            return true;
        }

        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "ALTER TABLE failed. table=%s column=%s error=%d",
                fromTableName,
                fromColumnName,
                alterErrorCode
            )
        );

        return false;
    }

    /**
     * 0と1だけを許可する真偽列の定義を返す。
     */
    static string booleanDefinition(const string fromColumnName, const int fromDefaultValue) {
        string definition = "INTEGER NOT NULL DEFAULT ";
        definition += IntegerToString(fromDefaultValue);
        definition += " CHECK(" + fromColumnName + " IN (0, 1))";

        return definition;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_COLUMN_MIGRATION_MQH
