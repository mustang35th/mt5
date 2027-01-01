//+------------------------------------------------------------------+
//|                                ZigZagElliotOutcomeConnection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteLookup.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * エントリー評価とH1推移研究の出力DBで同じ接続設定を使用する。
 */
class ZigZagElliotOutcomeConnection {
public:
    /**
     * 外部キーの有効化を確認してから、ロック待機時間を5秒に設定する。
     */
    static bool configure(const int fromDatabaseHandle, Logger &fromLogger) {
        if (!SqliteExecutor::executeSql(fromDatabaseHandle, "PRAGMA foreign_keys = ON",
                "enable foreign keys", fromLogger, __FUNCTION__)) {
            return false;
        }

        long isEnabled = 0;
        if (!SqliteLookup::readLong(fromDatabaseHandle, "PRAGMA foreign_keys", isEnabled,
                fromLogger, __FUNCTION__, "PRAGMA foreign_keys")) {
            return false;
        }

        if (isEnabled != 1) {
            fromLogger.error(__FUNCTION__, "Foreign keys are disabled.");

            return false;
        }

        return SqliteExecutor::executeSql(fromDatabaseHandle, "PRAGMA busy_timeout = 5000",
            "configure busy timeout", fromLogger, __FUNCTION__);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH
