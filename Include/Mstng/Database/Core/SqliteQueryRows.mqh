//+------------------------------------------------------------------+
//|                                              SqliteQueryRows.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_QUERY_ROWS_MQH
#define MSTNG_DATABASE_SQLITE_QUERY_ROWS_MQH

#include <Mstng\Database\Core\SqliteError.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 検索結果を読み込み、失敗時は途中までの結果を破棄する。
 * 行ごとの検査は各検索サービスで行う。
 */
class SqliteQueryRows {
public:
    /**
     * 1行を読み込む。正常な終端では取得行なしで成功を返す。
     */
    template<typename Row>
    static bool readNext(const int fromRequest, Row &fromRow, bool &fromHasRow,
            Logger &fromLogger, const string fromMethodName) {
        fromRow.reset();
        ResetLastError();
        fromHasRow = DatabaseReadBind(fromRequest, fromRow);
        int readErrorCode = GetLastError();
        if (fromHasRow) {
            return true;
        }

        if (readErrorCode == ERR_DATABASE_NO_MORE_DATA) {
            return true;
        }

        fromLogger.error(fromMethodName, StringFormat("DatabaseReadBind failed. error=%d", readErrorCode)
            + SqliteError::lockDetail(readErrorCode));

        return false;
    }

    /**
     * 次の行の直接読込先または追加先を確保する。
     */
    template<typename Row>
    static bool resize(Row &fromRows[], const int fromCount, const int fromReserve,
            Logger &fromLogger, const string fromMethodName) {
        if (ArrayResize(fromRows, fromCount, fromReserve) != fromCount) {
            fromLogger.error(fromMethodName, StringFormat("ArrayResize failed. requested=%d", fromCount));

            return false;
        }

        return true;
    }

    /**
     * 検査済みの行を末尾に追加する。
     */
    template<typename Row>
    static bool append(Row &fromRows[], Row &fromRow, const int fromReserve,
            Logger &fromLogger, const string fromMethodName) {
        int rowIndex = ArraySize(fromRows);
        if (!resize(fromRows, rowIndex + 1, fromReserve, fromLogger, fromMethodName)) {
            return false;
        }

        fromRows[rowIndex] = fromRow;

        return true;
    }

    /**
     * 検索要求を解放する。失敗時だけ取得済み配列を空にする。
     */
    template<typename Row>
    static bool finish(const int fromRequest, Row &fromRows[], const bool fromSuccess) {
        DatabaseFinalize(fromRequest);
        if (!fromSuccess) {
            ArrayResize(fromRows, 0);
        }

        return fromSuccess;
    }
};

#endif // MSTNG_DATABASE_SQLITE_QUERY_ROWS_MQH
