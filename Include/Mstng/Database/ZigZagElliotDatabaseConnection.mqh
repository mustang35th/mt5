//+------------------------------------------------------------------+
//|                               ZigZagElliotDatabaseConnection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_DATABASE_CONNECTION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_DATABASE_CONNECTION_MQH

#include <Mstng\Database\Core\SqliteBusyTimeout.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * アラート・観測の書込接続で共通の待機時間とWALを設定する。
 */
class ZigZagElliotDatabaseConnection {
public:
    /**
     * 通常保存時は5秒以上の待機を確認する。終了直前の待機解除は対象外。
     */
    static bool configure(const int fromDatabaseHandle, Logger &fromLogger) {
        if (!SqliteBusyTimeout::setBusyTimeout(fromDatabaseHandle, 5000, fromLogger, "", true)) {
            return false;
        }

        ResetLastError();
        int requestHandle = DatabasePrepare(fromDatabaseHandle, "PRAGMA journal_mode = WAL");
        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(__FUNCTION__, StringFormat("DatabasePrepare failed. error=%d", GetLastError()));

            return false;
        }

        string journalMode = "";
        bool isRead = DatabaseRead(requestHandle) && DatabaseColumnText(requestHandle, 0, journalMode);
        DatabaseFinalize(requestHandle);

        if (!isRead || (journalMode != "wal" && journalMode != "WAL")) {
            fromLogger.error(__FUNCTION__, "journal_mode verification failed. actual=" + journalMode);

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_DATABASE_CONNECTION_MQH
