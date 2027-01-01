//+------------------------------------------------------------------+
//|                                          JpyPipConversionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_JPY_PIP_CONVERSION_DAO_MQH
#define MSTNG_JPY_PIP_CONVERSION_DAO_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteTableColumns.mqh>
#include <Mstng\Database\Core\SqliteTimedRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * アラート・観測の親行へ保存時換算情報を追加する。既存行はNULLのまま保持する。
 */
class JpyPipConversionDao {
public:
    /**
     * 6列を原子的に追加する。既存DBの行・制約・インデックスは変更しない。
     */
    static bool migrate(const int fromDatabase, const string fromTable) {
        if (!allowedTable(fromTable) || !DatabaseExecute(fromDatabase, "SAVEPOINT jpy_conversion_schema")) {
            return false;
        }

        string columns = "";
        bool success = DatabaseExecute(fromDatabase, "UPDATE " + fromTable + " SET id=id WHERE 0")
            && readColumns(fromDatabase, fromTable, columns);
        string names[] = {"jpy_conversion_status", "jpy_conversion_rate", "jpy_conversion_pip_size",
            "jpy_conversion_rate_time", "jpy_conversion_captured_time", "jpy_conversion_symbol"};
        string types[] = {"TEXT", "REAL", "REAL", "INTEGER", "INTEGER", "TEXT"};
        for (int i = 0; success && i < ArraySize(names); i++) {
            if (StringFind(columns, "," + names[i] + ",") < 0) {
                success = DatabaseExecute(fromDatabase, "ALTER TABLE " + fromTable + " ADD COLUMN " + names[i] + " " + types[i]);
            }
        }

        if (success && DatabaseExecute(fromDatabase, "RELEASE jpy_conversion_schema")) {
            return true;
        }

        reportError("migrate", fromTable);
        DatabaseExecute(fromDatabase, "ROLLBACK TO jpy_conversion_schema");
        DatabaseExecute(fromDatabase, "RELEASE jpy_conversion_schema");

        return false;
    }

    /**
     * 新規親行に換算情報を保存する。呼出元のSnapshotトランザクションに参加する。
     */
    static bool save(const int fromDatabase, const string fromTable, const long fromId,
            const JpyPipConversion &fromValue, SqliteTimedRequest &fromRequest) {
        if (!allowedTable(fromTable) || fromId <= 0) {
            return false;
        }

        string sql = "UPDATE " + fromTable + " SET jpy_conversion_status=?1,jpy_conversion_rate=?2,"
            + "jpy_conversion_pip_size=?3,jpy_conversion_rate_time=?4,jpy_conversion_captured_time=?5,"
            + "jpy_conversion_symbol=?6 WHERE id=?7 AND jpy_conversion_status IS NULL";
        int request = fromRequest.prepare(fromDatabase, sql, "jpy.save");
        if (request == INVALID_HANDLE) {
            reportError("prepare save", fromTable, fromRequest.getPrepareError());

            return false;
        }

        bool success = DatabaseBind(request, 0, fromValue.status) && DatabaseBind(request, 1, fromValue.rate)
            && DatabaseBind(request, 2, fromValue.pipSize) && DatabaseBind(request, 3, (long)fromValue.rateTime)
            && DatabaseBind(request, 4, (long)fromValue.capturedTime) && DatabaseBind(request, 5, fromValue.symbolName)
            && DatabaseBind(request, 6, fromId);
        if (success) {
            success = SqliteExecutor::executeDml(request);
        }

        int errorCode = GetLastError();
        fromRequest.finish(success);
        if (!success) {
            reportError("save", fromTable, errorCode);
        }

        return success;
    }

    /**
     * 単発保存では要求を呼び出し内で解放する。
     */
    static bool save(const int fromDatabase, const string fromTable, const long fromId,
            const JpyPipConversion &fromValue) {
        SqliteTimedRequest request;

        return save(fromDatabase, fromTable, fromId, fromValue, request);
    }

    /**
     * 存在する列だけをSELECTへ追加する。旧DBの欠けた列はNULLにする。
     */
    static string projection(const string fromColumns, const string fromAlias) {
        string names[] = {"jpy_conversion_status", "jpy_conversion_rate", "jpy_conversion_pip_size",
            "jpy_conversion_rate_time", "jpy_conversion_captured_time", "jpy_conversion_symbol"};
        string result = "";
        for (int i = 0; i < ArraySize(names); i++) {
            if (i > 0) {
                result += ",";
            }

            if (StringFind(fromColumns, "," + names[i] + ",") >= 0) {
                result += fromAlias + names[i];
            } else {
                result += "NULL";
            }
        }

        return result;
    }

    /**
     * 6列を読み、欠損・不正を取得済み値として扱わない。
     */
    static void read(const int fromRequest, const int fromOffset, JpyPipConversion &fromValue) {
        fromValue.clear();
        if (DatabaseColumnType(fromRequest, fromOffset) == DATABASE_FIELD_TYPE_NULL) {
            return;
        }

        long rateTime = 0;
        long capturedTime = 0;
        bool success = DatabaseColumnText(fromRequest, fromOffset, fromValue.status)
            && DatabaseColumnDouble(fromRequest, fromOffset + 1, fromValue.rate)
            && DatabaseColumnDouble(fromRequest, fromOffset + 2, fromValue.pipSize)
            && DatabaseColumnLong(fromRequest, fromOffset + 3, rateTime)
            && DatabaseColumnLong(fromRequest, fromOffset + 4, capturedTime)
            && DatabaseColumnText(fromRequest, fromOffset + 5, fromValue.symbolName);
        fromValue.rateTime = (datetime)rateTime;
        fromValue.capturedTime = (datetime)capturedTime;
        if (!success || (fromValue.status != "UNAVAILABLE" && !fromValue.isValid())) {
            fromValue.status = "INVALID";
        }
    }

    /**
     * 保存アラート一件の換算を読取専用で取得する。旧DBを移行しない。
     * 同じ読取Snapshotで確認済みの列一覧を渡した場合は、列の再取得を省略する。
     */
    static bool load(const int fromDatabase, const string fromTable, const long fromId,
            JpyPipConversion &fromValue, const string fromColumns = "") {
        fromValue.clear();
        if (!allowedTable(fromTable)) {
            return false;
        }

        string columns = fromColumns;
        if (columns == "" && !readColumns(fromDatabase, fromTable, columns)) {
            return false;
        }

        int request = DatabasePrepare(fromDatabase, "SELECT " + projection(columns, "")
            + " FROM " + fromTable + " WHERE id=?1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromId) && DatabaseRead(request);
        if (success) {
            read(request, 0, fromValue);
        }

        DatabaseFinalize(request);

        return success;
    }

private:
    /**
     * 操作対象を固定する。
     */
    static bool allowedTable(const string fromTable) {
        return fromTable == "zigzag_elliot_alerts" || fromTable == "zigzag_elliot_observations";
    }

    /**
     * SQLiteの列一覧をカンマで囲んで取得する。
     */
    static bool readColumns(const int fromDatabase, const string fromTable, string &fromColumns) {
        fromColumns = ",";
        int request = DatabasePrepare(fromDatabase, "PRAGMA table_info(" + fromTable + ")");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool columnFailed = false;
        bool success = SqliteTableColumns::readNames(request, fromColumns, columnFailed) && fromColumns != ",";
        DatabaseFinalize(request);

        return success;
    }

    /**
     * 保存エラーを共通形式で記録する。
     */
    static void reportError(const string fromOperation, const string fromTable, const int fromCode = -1) {
        int error = fromCode;
        if (error == -1) {
            error = GetLastError();
        }

        Logger logger;
        logger.error(__FUNCTION__, StringFormat("JPY conversion %s failed. table=%s error=%d", fromOperation, fromTable, error));
    }
};

#endif
