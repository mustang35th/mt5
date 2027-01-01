//+------------------------------------------------------------------+
//|                                         ZigZagElliotQueryLog.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_QUERY_LOG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_QUERY_LOG_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 分析用クエリの失敗を呼び出し元と元のエラーコードで記録する。
 */
class ZigZagElliotQueryLog {
public:
    /**
     * SQLの準備・バインド・読込の失敗を記録する。
     */
    static void error(Logger &fromLogger, const string fromMethodName,
            const string fromOperation, const int fromErrorCode) {
        fromLogger.error(fromMethodName, StringFormat("%s failed. error=%d", fromOperation, fromErrorCode));
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_QUERY_LOG_MQH
