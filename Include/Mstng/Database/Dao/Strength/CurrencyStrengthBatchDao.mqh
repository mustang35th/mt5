//+------------------------------------------------------------------+
//|                                     CurrencyStrengthBatchDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_BATCH_DAO_MQH
#define MSTNG_CURRENCY_STRENGTH_BATCH_DAO_MQH

#include <Mstng\Database\Core\SqliteConnectionCheck.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 票内訳と通貨別集計結果の一括操作。トランザクションは保存サービスが管理する。
 */
template<typename Entity>
class CurrencyStrengthBatchDao {
protected:
    /** 使用中のDB接続。 */
    int databaseHandle;

    /** DAOのログ。 */
    Logger logger;

    /**
     * テーブル固有の列順で値を設定する。
     */
    virtual bool bindRow(const int fromRequestHandle, Entity &fromEntity) = 0;

    /**
     * 1件目で準備したリクエストを使い回し、失敗時も必ず解放する。
     */
    bool insertRows(const string fromSql, Entity &fromEntities[], const string fromOperation,
            const string fromMethod) {
        int entityCount = ArraySize(fromEntities);
        ResetLastError();
        int requestHandle = DatabasePrepare(this.databaseHandle, fromSql);

        if (requestHandle == INVALID_HANDLE) {
            this.logger.error(
                fromMethod,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        for (int i = 0; i < entityCount; i++) {
            if (i > 0) {
                ResetLastError();

                if (!DatabaseReset(requestHandle)) {
                    int resetErrorCode = GetLastError();
                    DatabaseFinalize(requestHandle);
                    this.logger.error(
                        fromMethod,
                        StringFormat(
                            "DatabaseReset failed. index=%d error=%d",
                            i,
                            resetErrorCode
                        )
                    );

                    return false;
                }
            }

            ResetLastError();

            if (!this.bindRow(requestHandle, fromEntities[i])) {
                int bindErrorCode = GetLastError();
                DatabaseFinalize(requestHandle);
                this.logger.error(
                    fromMethod,
                    StringFormat(
                        "DatabaseBind failed. index=%d error=%d",
                        i,
                        bindErrorCode
                    )
                );

                return false;
            }

            if (!SqliteExecutor::executeRequest(
                this.logger, requestHandle,
                fromMethod,
                StringFormat("%s index=%d", fromOperation, i)
            )) {
                DatabaseFinalize(requestHandle);

                return false;
            }
        }

        DatabaseFinalize(requestHandle);

        return true;
    }

    /**
     * 固定のテーブル名と集計IDで対象行を削除する。
     */
    bool deleteRows(const long fromRunId, const string fromTable, const string fromOperation,
            const string fromMethod) {
        if (!this.isDatabaseReady(fromMethod)) {
            return false;
        }

        string sql = "DELETE FROM " + fromTable + " ";
        sql += "WHERE run_id = ?1";

        ResetLastError();
        int requestHandle = DatabasePrepare(this.databaseHandle, sql);

        if (requestHandle == INVALID_HANDLE) {
            this.logger.error(
                fromMethod,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseBind(requestHandle, 0, fromRunId)) {
            int bindErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            this.logger.error(
                fromMethod,
                StringFormat("DatabaseBind failed. error=%d", bindErrorCode)
            );

            return false;
        }

        bool isExecuted = SqliteExecutor::executeRequest(
            this.logger, requestHandle,
            fromMethod,
            fromOperation
        );

        DatabaseFinalize(requestHandle);

        return isExecuted;
    }

    /**
     * データベースハンドルが利用可能か確認する。
     *
     * @param fromMethodName 呼び出し元メソッド名。
     * @return 利用可能な場合はtrue。
     */
    bool isDatabaseReady(const string fromMethodName) {
        return SqliteConnectionCheck::isDatabaseReady(this.databaseHandle, this.logger, fromMethodName);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_BATCH_DAO_MQH
