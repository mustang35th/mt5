//+------------------------------------------------------------------+
//|                                              SqliteInsertDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_INSERT_DAO_MQH
#define MSTNG_SQLITE_INSERT_DAO_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 同一の接続・SQL・バインド列で再利用するINSERTを遅延準備する。
 * リクエストの所有とNULL条件に応じた再利用先の選択は派生DAOが行う。
 */
class SqliteInsertDao {
protected:
    /**
     * 初回または解放後に限り、保存先のSQLを組み立てる。
     */
    int getOrPrepareInsert(SqliteReusableRequest &fromRequest, const int fromDatabaseHandle,
            Logger &fromLogger, const string fromMethodName) {
        int handle = fromRequest.getHandleFor(fromDatabaseHandle);
        if (handle != INVALID_HANDLE) {
            return handle;
        }

        return SqliteExecutor::prepareInsert(fromRequest, fromDatabaseHandle,
            this.buildInsertSql(), fromLogger, fromMethodName);
    }

    /**
     * 保存先のテーブルと列に対応するINSERT文を返す。
     */
    virtual string buildInsertSql() = 0;
};

#endif // MSTNG_SQLITE_INSERT_DAO_MQH
