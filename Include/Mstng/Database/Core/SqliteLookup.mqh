//+------------------------------------------------------------------+
//|                                                 SqliteLookup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_LOOKUP_MQH
#define MSTNG_SQLITE_LOOKUP_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 使い切りの単一行検索を管理する。再利用する検索ハンドルは対象外。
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
            fromLogger.error(fromMethodName, StringFormat("DatabasePrepare failed. error=%d", GetLastError()));
        } else {
            ResetLastError();
        }

        return handle;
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

        ResetLastError();
        if (!DatabaseRead(fromHandle)) {
            int readError = GetLastError();
            DatabaseFinalize(fromHandle);
            if (readError == ERR_DATABASE_NO_MORE_DATA) {
                return true;
            }

            fromLogger.error(fromMethodName, StringFormat("DatabaseRead failed. error=%d", readError));

            return false;
        }

        fromHasRow = true;
        ResetLastError();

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
            fromLogger.error(fromMethodName, StringFormat(fromOperation + " failed. error=%d", errorCode));
        }

        return fromSuccess;
    }
};

#endif // MSTNG_SQLITE_LOOKUP_MQH
