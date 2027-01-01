//+------------------------------------------------------------------+
//|                                       SqliteContextResources.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_CONTEXT_RESOURCES_MQH
#define MSTNG_SQLITE_CONTEXT_RESOURCES_MQH

#include <Mstng\Database\SqliteDatabase.mqh>

/**
 * コンテキストが所有するサービス、DAO、書込用DB接続を管理する。
 * 各リソースの解放順は所有元で指定する。
 */
class SqliteContextResources {
public:
    /**
     * 書込用または読取専用の接続を作成する。接続失敗時に未使用のDBを残さない。
     */
    static SqliteDatabase *openDatabase(const string fromFileName, const bool fromUseCommonFolder,
            const bool fromReadOnly = false) {
        SqliteDatabase *database = new SqliteDatabase(fromFileName, fromUseCommonFolder);

        if (database == NULL) {
            return NULL;
        }

        bool opened = false;
        if (fromReadOnly) {
            opened = database.openReadOnly();
        } else {
            opened = database.open();
        }

        if (!opened) {
            SqliteContextResources::closeDatabase(database);

            return NULL;
        }

        return database;
    }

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
            SqliteContextResources::release(fromDatabase);
        }
    }
};

#endif // MSTNG_SQLITE_CONTEXT_RESOURCES_MQH
