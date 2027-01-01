//+------------------------------------------------------------------+
//|                                  ZigZagElliotDatabaseRelease.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_DATABASE_RELEASE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_DATABASE_RELEASE_MQH

#include <Mstng\Database\SqliteDatabase.mqh>

/**
 * コンテキストが所有するサービス、DAO、DB接続を解放する。
 * 各リソースの解放順は所有元で指定する。
 */
class ZigZagElliotDatabaseRelease {
public:
    /**
     * 動的に生成したリソースを解放して参照をクリアする。
     */
    template<typename Resource>
    static void release(Resource *&fromResource) {
        if (fromResource != NULL) {
            delete fromResource;
            fromResource = NULL;
        }
    }

    /**
     * サービスとDAOの解放後にDB接続を閉じる。
     */
    static void closeDatabase(SqliteDatabase *&fromDatabase) {
        if (fromDatabase != NULL) {
            fromDatabase.close();
            ZigZagElliotDatabaseRelease::release(fromDatabase);
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_DATABASE_RELEASE_MQH
