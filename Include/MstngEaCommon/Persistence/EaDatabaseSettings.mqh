//+------------------------------------------------------------------+
//|                                           EaDatabaseSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EADATABASESETTINGS_MQH
#define MSTNGEACOMMON_PERSISTENCE_EADATABASESETTINGS_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * 3EAのSQLite接続に共通の設定を適用し、実際に有効な値を照合する。
 * 既存DBの検査・作成・移行の順序は各DatabaseContextが管理する。
 */
class EaDatabaseSettings {
public:
    /**
     * 外部キー制約、ロック待ち時間、WALを順に設定する。
     * @return すべての設定と読取結果が一致した場合true
     */
    static bool apply(const int fromHandle, const int fromBusyTimeoutMilliseconds) {
        if (fromBusyTimeoutMilliseconds < 0
                || !EaSql::execute(fromHandle, "PRAGMA foreign_keys=ON")
                || !EaSql::execute(fromHandle, "PRAGMA busy_timeout=" + IntegerToString(fromBusyTimeoutMilliseconds))
                || !EaSql::execute(fromHandle, "PRAGMA journal_mode=WAL")) {
            return false;
        }

        long foreignKeys = 0;
        long timeout = 0;
        string journalMode = "";
        if (!EaSql::scalar(fromHandle, "PRAGMA foreign_keys", foreignKeys)
                || !EaSql::scalar(fromHandle, "PRAGMA busy_timeout", timeout)
                || !EaSql::readText(fromHandle, "PRAGMA journal_mode", journalMode)) {
            return false;
        }

        return foreignKeys == 1 && timeout == fromBusyTimeoutMilliseconds && journalMode == "wal";
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EADATABASESETTINGS_MQH
