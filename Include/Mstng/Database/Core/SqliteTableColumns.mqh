//+------------------------------------------------------------------+
//|                                           SqliteTableColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_TABLE_COLUMNS_MQH
#define MSTNG_SQLITE_TABLE_COLUMNS_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 固定のテーブル名を使って列を検査する。未検出と照会失敗を区別する。
 */
class SqliteTableColumns {
public:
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
     * 未登録の列を追加し、実行結果をそのまま返す。
     */
    static bool addIfMissing(const int fromHandle, const string fromTable, const string fromName,
            const string fromDefinition, const string fromOperation, Logger &fromLogger) {
        bool found = false;
        if (!hasColumn(fromHandle, fromTable, fromName, found, fromLogger)) {
            return false;
        }

        if (found) {
            return true;
        }

        string sql = "ALTER TABLE " + fromTable + " ADD COLUMN " + fromName + " " + fromDefinition;

        return SqliteExecutor::executeSql(fromHandle, sql, fromOperation, fromLogger, "executeSql");
    }
};

#endif // MSTNG_SQLITE_TABLE_COLUMNS_MQH
