//+------------------------------------------------------------------+
//|                                                 SqliteLookup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_LOOKUP_MQH
#define MSTNG_SQLITE_LOOKUP_MQH

#include <Mstng\Database\Core\SqliteError.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 使い切りの検索の準備・解放と単一行の読込を管理する。再利用する検索ハンドルは対象外。
 */
class SqliteLookup {
public:
    /**
     * 検索を準備し、バインド前のエラー状態をクリアする。
     */
    static int prepare(const int fromDatabase, const string fromSql,
            Logger &fromLogger, const string fromMethodName) {
        ResetLastError();
        int handle = DatabasePrepare(fromDatabase, fromSql);
        if (handle == INVALID_HANDLE) {
            int errorCode = GetLastError();
            fromLogger.error(fromMethodName, StringFormat("DatabasePrepare failed. error=%d", errorCode)
                + SqliteError::lockDetail(errorCode));
        } else {
            ResetLastError();
        }

        return handle;
    }

    /**
     * 先頭の整数パラメーター1個を設定し、成功時だけ呼び出し元に解放を委ねる。
     */
    static int prepareBoundLong(const int fromDatabase, const string fromSql, const long fromValue,
            Logger &fromLogger, const string fromMethodName) {
        int handle = prepare(fromDatabase, fromSql, fromLogger, fromMethodName);
        if (handle == INVALID_HANDLE) {
            return INVALID_HANDLE;
        }

        if (!DatabaseBind(handle, 0, fromValue)) {
            finish(handle, false, fromLogger, fromMethodName, "DatabaseBind");

            return INVALID_HANDLE;
        }

        return handle;
    }

    /**
     * 1行進めて正常終端と失敗を区別する。要求は呼び出し元で解放する。
     */
    static bool readNext(const int fromRequest, bool &fromHasRow) {
        ResetLastError();
        fromHasRow = DatabaseRead(fromRequest);

        return fromHasRow || GetLastError() == ERR_DATABASE_NO_MORE_DATA;
    }

    /**
     * 失敗または該当なしの場合は解放する。行がある場合だけ呼び出し側でfinishする。
     *
     * @param fromHasRow 列を取得できる行がある場合true。
     * @return 該当なしを含め、検索に成功した場合true。
     */
    static bool readFirst(const int fromHandle, const bool fromBound, bool &fromHasRow,
            Logger &fromLogger, const string fromMethodName) {
        fromHasRow = false;
        if (!fromBound) {
            return finish(fromHandle, false, fromLogger, fromMethodName, "DatabaseBind");
        }

        if (!readNext(fromHandle, fromHasRow)) {
            return finish(fromHandle, false, fromLogger, fromMethodName, "DatabaseRead");
        }

        if (!fromHasRow) {
            DatabaseFinalize(fromHandle);

            return true;
        }

        ResetLastError();

        return true;
    }

    /**
     * DatabaseReadBindの単一行取得後またはループ終了時に要求を解放する。
     * 行がない場合は正常終端だけを成功とし、読込失敗時には解放前の番号を残す。
     */
    static bool finishReadBind(const int fromHandle, const bool fromRead,
            Logger &fromLogger, const string fromMethodName) {
        bool success = fromRead || GetLastError() == ERR_DATABASE_NO_MORE_DATA;

        return finish(fromHandle, success, fromLogger, fromMethodName, "DatabaseReadBind");
    }

    /**
     * 集計など必ず1行必要な検索を読み進める。行なしも失敗として解放する。
     * 成功時だけ呼び出し元が列を取得して解放する。
     */
    static bool readRequired(const int fromHandle, Logger &fromLogger, const string fromMethodName,
            const string fromOperation = "DatabaseRead") {
        ResetLastError();
        if (!DatabaseRead(fromHandle)) {
            return finish(fromHandle, false, fromLogger, fromMethodName, fromOperation);
        }

        return true;
    }

    /**
     * COUNT(*) の単一結果を読み取る。取得失敗や行なしを件数0と区別する。
     */
    static bool readCount(const int fromDatabase, const string fromSql, long &fromCount,
            Logger &fromLogger, const string fromMethodName) {
        return readLong(fromDatabase, fromSql, fromCount, fromLogger, fromMethodName, "COUNT(*)");
    }

    /**
     * 単一の整数を取得する。行がない場合や失敗時は格納先を0に戻す。
     */
    static bool readLong(const int fromDatabase, const string fromSql, long &fromValue,
            Logger &fromLogger, const string fromMethodName, const string fromLabel) {
        fromValue = 0;
        int handle = prepare(fromDatabase, fromSql, fromLogger, fromMethodName);
        if (handle == INVALID_HANDLE) {
            return false;
        }

        return readBoundLong(handle, true, fromValue, fromLogger, fromMethodName, fromLabel);
    }

    /**
     * 準備済みの単発検索から必須の1列目を読み、バインド失敗時もハンドルを解放する。
     */
    static bool readBoundLong(const int handle, const bool fromBound, long &fromValue,
            Logger &fromLogger, const string fromMethodName, const string fromLabel) {
        fromValue = 0;
        bool hasRow = false;
        if (!readFirst(handle, fromBound, hasRow, fromLogger, fromMethodName)) {
            return false;
        }

        if (!hasRow) {
            fromLogger.error(fromMethodName, fromLabel + " returned no row.");

            return false;
        }

        long value = 0;
        bool success = DatabaseColumnLong(handle, 0, value);
        if (!finish(handle, success, fromLogger, fromMethodName, "DatabaseColumnLong")) {
            return false;
        }

        fromValue = value;

        return true;
    }

    /**
     * 解放前にエラーを退避してから検索を終了する。
     */
    static bool finish(const int fromHandle, const bool fromSuccess, Logger &fromLogger,
            const string fromMethodName, const string fromOperation) {
        int errorCode = GetLastError();
        DatabaseFinalize(fromHandle);
        if (!fromSuccess) {
            fromLogger.error(fromMethodName, StringFormat(fromOperation + " failed. error=%d", errorCode)
                + SqliteError::lockDetail(errorCode));
        }

        return fromSuccess;
    }
};

#endif // MSTNG_SQLITE_LOOKUP_MQH
