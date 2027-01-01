//+------------------------------------------------------------------+
//|                                ZigZagElliotOutcomeConnection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH

#include <Mstng\Database\Core\SqliteBusyTimeout.mqh>
#include <Mstng\Database\Core\SqliteConnectionCheck.mqh>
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
        if (!SqliteConnectionCheck::enableForeignKeys(fromDatabaseHandle, fromLogger, __FUNCTION__)) {
            return false;
        }

        return SqliteBusyTimeout::setBusyTimeout(fromDatabaseHandle, 5000, fromLogger, "configure busy timeout");
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_CONNECTION_MQH
