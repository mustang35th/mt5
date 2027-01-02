//+------------------------------------------------------------------+
//|                                           SqliteTableColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_TABLE_COLUMNS_MQH
#define MSTNG_SQLITE_TABLE_COLUMNS_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Core\SqliteError.mqh>
#include <Mstng\Database\Core\SqliteLookup.mqh>
#include <Mstng\Database\Core\SqliteRequestStats.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 固定のテーブル名を使って列を検査する。未検出と照会失敗を区別する。
 */
class SqliteTableColumns {
public:
    /**
     * 取得済みのカンマ区切り列一覧に、指定した列がすべて含まれるか確認する。
     */
    static bool containsAll(const string fromColumns, const string fromRequired) {
        string names[];
        int count = StringSplit(fromRequired, ',', names);
        for (int i = 0; i < count; i++) {
            if (StringFind(fromColumns, "," + names[i] + ",") < 0) {
                return false;
            }
        }

        return true;
    }

    /**
     * 固定名のテーブルが存在するか検査する。未作成と照会失敗を区別する。
     */
    static bool hasTable(const int fromHandle, const string fromTable, bool &fromExists,
            Logger &fromLogger, const string fromMethodName) {
        fromExists = false;
        int request = SqliteLookup::prepare(fromHandle,
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=?", fromLogger, fromMethodName);
        if (request == INVALID_HANDLE) {
            return false;
        }

        long count = 0;
        bool bound = DatabaseBind(request, 0, fromTable);
        if (!SqliteLookup::readBoundLong(request, bound, count, fromLogger, fromMethodName, "table count")
                || count < 0) {
            return false;
        }

        fromExists = count > 0;

        return true;
    }

    /**
     * table_infoの列名一覧を読み取る。要求の解放と空テーブルの扱いは呼び出し側が決める。
     */
    static bool readNames(const int fromRequest, string &fromColumns, bool &fromColumnFailed) {
        fromColumnFailed = false;
        fromColumns = ",";
        ResetLastError();
        while (DatabaseRead(fromRequest)) {
            string name = "";
            if (!SqliteColumnReader::readTextValue(fromRequest, 1, name)) {
                fromColumnFailed = true;

                return false;
            }

            fromColumns += name + ",";
            ResetLastError();
        }

        return GetLastError() == ERR_DATABASE_NO_MORE_DATA;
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
        bool found[];

        return checkColumns(fromDatabaseHandle, fromTableName, fromColumnNames, found, fromHasAllColumns,
            fromLogger, fromLogTable);
    }

    /**
     * 列一覧を一度だけ調べ、不足した列を定義順に追加する。結果は接続間で保持しない。
     */
    static bool addMissingColumns(const int fromHandle, const string fromTable, const string &fromNames[],
            const string &fromDefinitions[], const string fromLabel, Logger &fromLogger,
            const bool fromLogAdded = false) {
        int count = ArraySize(fromNames);
        if (count == 0 || count != ArraySize(fromDefinitions)) {
            fromLogger.error(__FUNCTION__, fromLabel + " invalid column definitions.");

            return false;
        }

        bool found[];
        bool complete = false;
        if (!checkColumns(fromHandle, fromTable, fromNames, found, complete, fromLogger, false)) {
            return false;
        }

        if (complete) {
            return true;
        }

        for (int i = 0; i < count; i++) {
            if (!found[i] && !addColumn(fromHandle, fromTable, fromNames[i], fromDefinitions[i], fromLabel,
                    fromLogger, false, fromLogAdded)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 列不足と照会エラーを区別し、不足時だけ追加を試みる。
     */
    static bool addIfMissing(const int fromHandle, const string fromTable, const string fromName,
            const string fromDefinition, const string fromOperation, Logger &fromLogger,
            const bool fromLogConcurrentAdd = false, const bool fromLogAdded = false) {
        bool found = false;
        if (!hasColumn(fromHandle, fromTable, fromName, found, fromLogger, fromLogConcurrentAdd)) {
            return false;
        }

        return found || addColumn(fromHandle, fromTable, fromName, fromDefinition, fromOperation,
            fromLogger, fromLogConcurrentAdd, fromLogAdded);
    }

private:
    /**
     * 列ごとの照合結果と全列の有無を同じ検査で取得する。
     */
    static bool checkColumns(const int fromDatabaseHandle, const string fromTableName,
            const string &fromColumnNames[], bool &fromFound[], bool &fromHasAllColumns,
            Logger &fromLogger, const bool fromLogTable) {
        fromHasAllColumns = false;
        if (ArrayResize(fromFound, ArraySize(fromColumnNames)) != ArraySize(fromColumnNames)) {
            fromLogger.error(__FUNCTION__, "ArrayResize failed.");

            return false;
        }

        ArrayInitialize(fromFound, false);
        static SqliteRequestStats stats;
        ulong started = GetMicrosecondCount();
        bool success = inspectColumns(fromDatabaseHandle, fromTableName, fromColumnNames, fromFound, fromHasAllColumns,
            fromLogger, fromLogTable);

        return stats.recordOperation("schema.columns", started, success);
    }

    /**
     * ALTER失敗時には別接続による追加済みかを再確認し、失敗時は元のエラーを残す。
     */
    static bool addColumn(const int fromHandle, const string fromTable, const string fromName,
            const string fromDefinition, const string fromOperation, Logger &fromLogger,
            const bool fromLogConcurrentAdd, const bool fromLogAdded) {
        string sql = "ALTER TABLE " + fromTable + " ADD COLUMN " + fromName + " " + fromDefinition;
        ResetLastError();
        if (DatabaseExecute(fromHandle, sql)) {
            if (fromLogAdded && !fromLogConcurrentAdd) {
                fromLogger.info(__FUNCTION__, fromOperation + " column added. table=" + fromTable + " column=" + fromName);
            }

            return true;
        }

        int alterError = GetLastError();
        bool found = false;
        if (hasColumn(fromHandle, fromTable, fromName, found, fromLogger, fromLogConcurrentAdd) && found) {
            if (fromLogConcurrentAdd) {
                fromLogger.info(__FUNCTION__, StringFormat(
                    "Column was added by another connection. table=%s column=%s", fromTable, fromName));
            }

            return true;
        }

        fromLogger.error(__FUNCTION__, StringFormat("ALTER TABLE failed. table=%s column=%s error=%d",
            fromTable, fromName, alterError) + SqliteError::lockDetail(alterError));

        return false;
    }

    /**
     * 対象列がすべて見つかるか終端に達するまで検査する。
     */
    static bool inspectColumns(const int fromDatabaseHandle, const string fromTableName,
            const string &fromColumnNames[], bool &fromFound[], bool &fromHasAllColumns,
            Logger &fromLogger, const bool fromLogTable) {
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
                if (!fromFound[i] && columnName == fromColumnNames[i]) {
                    fromFound[i] = true;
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
};

#endif // MSTNG_SQLITE_TABLE_COLUMNS_MQH
