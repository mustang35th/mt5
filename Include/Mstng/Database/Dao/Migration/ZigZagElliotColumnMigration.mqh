//+------------------------------------------------------------------+
//|                                  ZigZagElliotColumnMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_COLUMN_MIGRATION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_COLUMN_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * アラート・観測の既知のテーブルと列だけを対象にする。
 * 単独で移行する列群はトランザクションを管理し、ほかの移行の一部では列追加のみを行う。
 */
class ZigZagElliotColumnMigration {
public:
    /**
     * 列名と定義の件数が一致し、両方の配列をコピーできた場合だけ成功とする。
     */
    static bool copyDefinitions(const string &fromNames[], const string &fromDefinitions[],
            string &toNames[], string &toDefinitions[]) {
        int count = ArraySize(fromNames);

        return count == ArraySize(fromDefinitions)
            && ArrayCopy(toNames, fromNames) == count
            && ArrayCopy(toDefinitions, fromDefinitions) == count;
    }

    /**
     * 既知のテーブル名から再構築前の定義を取得する。
     */
    static bool readTableSql(const int fromDatabaseHandle, const string fromTableName,
            string &fromTableSql, Logger &fromLogger, const string fromMethodName) {
        fromTableSql = "";
        string sql = "SELECT sql FROM sqlite_master WHERE type='table' AND name='" + fromTableName + "'";
        ResetLastError();
        int request = DatabasePrepare(fromDatabaseHandle, sql);
        if (request == INVALID_HANDLE) {
            fromLogger.error(fromMethodName, StringFormat("DatabasePrepare failed. error=%d", GetLastError()));

            return false;
        }

        ResetLastError();
        bool success = DatabaseRead(request);
        if (!success) {
            fromLogger.error(fromMethodName, StringFormat("DatabaseRead failed. error=%d", GetLastError()));
        } else {
            ResetLastError();
            success = DatabaseColumnText(request, 0, fromTableSql);
            if (!success) {
                fromLogger.error(fromMethodName, StringFormat("DatabaseColumnText failed. error=%d", GetLastError()));
            }
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 単独の列移行では不足時だけ書込ロックを取得し、追加前に存在を再確認する。
     */
    static bool migrateSingleColumn(const int fromDatabaseHandle, const string fromTableName,
            const string fromColumnName, const string fromDefinition, const string fromLogLabel,
            const string fromLockLabel, Logger &fromLogger, const string fromMethodName) {
        string columns[1];
        string definitions[1];
        columns[0] = fromColumnName;
        definitions[0] = fromDefinition;

        return migrateColumns(fromDatabaseHandle, fromTableName, columns, definitions, fromLogLabel,
            fromLockLabel, fromLogger, fromMethodName);
    }

    /**
     * 列が不足した場合だけ書込ロックを取得し、列群を一括で移行する。
     */
    static bool migrateColumns(const int fromDatabaseHandle, const string fromTableName,
            const string &fromColumnNames[], const string &fromDefinitions[], const string fromLogLabel,
            const string fromLockLabel, Logger &fromLogger, const string fromMethodName) {
        if (fromDatabaseHandle == INVALID_HANDLE) {
            fromLogger.error(fromMethodName, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        bool exists = false;
        if (!hasAllColumns(fromDatabaseHandle, fromTableName, fromColumnNames, exists, fromLogger)) {
            return false;
        }

        if (exists) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, fromTableName, fromLockLabel, fromLogger, fromMethodName)) {
            return false;
        }

        if (!ensureColumns(fromDatabaseHandle, fromTableName, fromColumnNames, fromDefinitions, fromLogLabel, fromLogger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, fromLogger, fromMethodName);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, fromLogger, fromMethodName);
    }

    /**
     * 列の検査に成功した場合のみ存在有無を利用できる。SQLの終端とエラーを区別する。
     */
    static bool hasColumn(const int fromDatabaseHandle, const string fromTableName, const string fromColumnName,
            bool &fromHasColumn, Logger &fromLogger, const bool fromLogTable = false) {
        string columns[1];
        columns[0] = fromColumnName;

        return hasAllColumns(fromDatabaseHandle, fromTableName, columns, fromHasColumn, fromLogger, fromLogTable);
    }

    /**
     * 一度のテーブル検査で必要列を照合する。取得失敗と列不足を区別する。
     * 列の追加中はキャッシュせず、ロック取得後と追加競合時に再検査する。
     */
    static bool hasAllColumns(const int fromDatabaseHandle, const string fromTableName,
            const string &fromColumnNames[], bool &fromHasAllColumns, Logger &fromLogger,
            const bool fromLogTable = false) {
        int total = ArraySize(fromColumnNames);
        int matched = 0;
        fromHasAllColumns = false;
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

            for (int i = 0; i < total; i++) {
                if (columnName == fromColumnNames[i]) {
                    matched++;
                }
            }

            if (matched == total) {
                break;
            }
        }

        DatabaseFinalize(request);
        fromHasAllColumns = success && matched == total;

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
        Logger &fromLogger,
        const bool fromLogConcurrentAdd = false
    ) {
        bool hasColumnValue = false;

        if (!hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnValue,
                fromLogger, fromLogConcurrentAdd)) {
            return false;
        }

        if (hasColumnValue) {
            return true;
        }

        string sql = "ALTER TABLE " + fromTableName + " ADD COLUMN ";
        sql += fromColumnName + " " + fromColumnDefinition;
        ResetLastError();

        if (DatabaseExecute(fromDatabaseHandle, sql)) {
            if (!fromLogConcurrentAdd) {
                fromLogger.info(__FUNCTION__, fromLogLabel + " column added. table=" + fromTableName
                    + " column=" + fromColumnName);
            }

            return true;
        }

        int alterErrorCode = GetLastError();
        bool hasColumnAfterFailure = false;

        if (hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnAfterFailure,
                fromLogger, fromLogConcurrentAdd) && hasColumnAfterFailure) {
            if (fromLogConcurrentAdd) {
                fromLogger.info(__FUNCTION__, StringFormat(
                    "Column was added by another connection. table=%s column=%s", fromTableName, fromColumnName
                ));
            }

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
     * 不足列を定義順に追加し、最初の失敗で停止する。トランザクションは呼出元で管理する。
     */
    static bool ensureColumns(const int fromDatabaseHandle, const string fromTableName,
            const string &fromColumnNames[], const string &fromDefinitions[], const string fromLogLabel,
            Logger &fromLogger) {
        int total = ArraySize(fromColumnNames);
        if (total == 0 || total != ArraySize(fromDefinitions)) {
            fromLogger.error(__FUNCTION__, fromLogLabel + " invalid column definitions.");
            return false;
        }

        for (int i = 0; i < total; i++) {
            if (!ensureColumn(fromDatabaseHandle, fromTableName, fromColumnNames[i],
                    fromDefinitions[i], fromLogLabel, fromLogger)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 列数を検証済みの追加列一覧を、同じ順序で新規テーブル定義に反映する。
     */
    static void appendDefinitions(string &fromSql, const string &fromNames[], const string &fromDefinitions[]) {
        for (int i = 0; i < ArraySize(fromNames); i++) {
            fromSql += fromNames[i] + " " + fromDefinitions[i] + ",";
        }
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
