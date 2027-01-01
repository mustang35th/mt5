//+------------------------------------------------------------------+
//|                                   ZigZagElliotSourceRunQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH
#define MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * エントリー評価・H1推移研究の分析元RunをIDで1件取得する。
 * 検索条件と取得後のデータ検証は分析ごとに行う。
 */
class ZigZagElliotSourceRunQuery {
public:
    /**
     * 未該当は正常終了とし、DB操作失敗と区別する。呼出元は検索前に取得先を初期化する。
     */
    template<typename RunInfo>
    static bool readById(const int fromDatabaseHandle, const string fromSql, const long fromRunId,
            RunInfo &fromInfo, bool &fromFound, Logger &fromLogger, const string fromMethodName) {
        fromFound = false;
        ResetLastError();
        int requestHandle = DatabasePrepare(fromDatabaseHandle, fromSql);
        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(fromMethodName, StringFormat("DatabasePrepare failed. error=%d", GetLastError()));

            return false;
        }

        ResetLastError();
        if (!DatabaseBind(requestHandle, 0, fromRunId)) {
            int bindErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(fromMethodName, StringFormat("DatabaseBind failed. error=%d", bindErrorCode));

            return false;
        }

        ResetLastError();
        fromFound = DatabaseReadBind(requestHandle, fromInfo);
        int readErrorCode = GetLastError();
        DatabaseFinalize(requestHandle);

        if (!fromFound) {
            fromInfo.reset();
            if (readErrorCode != ERR_DATABASE_NO_MORE_DATA) {
                fromLogger.error(fromMethodName, StringFormat("DatabaseReadBind failed. error=%d", readErrorCode));

                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH
