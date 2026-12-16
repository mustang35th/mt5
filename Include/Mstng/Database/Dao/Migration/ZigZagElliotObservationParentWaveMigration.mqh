//+------------------------------------------------------------------+
//|                   ZigZagElliotObservationParentWaveMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * M5観測と元・補正アラートの時間足テーブルへ親波列を非破壊で追加するクラス。
 *
 * 既存行は未記録のNULLとして保持し、価格履歴からの補完を行わない。
 * M5観測は呼び出し元のトランザクション、アラートは不足列がある場合だけ専用のトランザクションを使う。
 */
class ZigZagElliotObservationParentWaveMigration {
public:
    /**
     * 指定した時間足テーブルに親波12列が存在することを保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableName 追加先の固定テーブル名。省略時はM5観測。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(
        const int fromDatabaseHandle,
        const string fromTableName = "zigzag_elliot_observation_timeframes"
    ) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        bool isAlert = fromTableName == "zigzag_elliot_alert_timeframes"
            || fromTableName == "zigzag_elliot_alert_corrected_timeframes";
        if (!isAlert && fromTableName != "zigzag_elliot_observation_timeframes") {
            return false;
        }

        string columnNames[] = {
            "parent_info_status",
            "parent_wave_index",
            "parent_wave_label",
            "parent_is_uptrend",
            "parent_pips_diff",
            "parent_ratio_status",
            "parent_ratio_type",
            "parent_ratio",
            "parent_start_time",
            "parent_end_time",
            "parent_start_rate",
            "parent_end_rate"
        };
        string columnDefinitions[] = {
            "TEXT CHECK(parent_info_status IS NULL OR parent_info_status IN ('NOT_APPLICABLE', 'UNAVAILABLE', 'AVAILABLE'))",
            "INTEGER",
            "TEXT",
            "INTEGER CHECK(parent_is_uptrend IS NULL OR parent_is_uptrend IN (-1, 0, 1))",
            "REAL",
            "TEXT CHECK(parent_ratio_status IS NULL OR parent_ratio_status IN ('NOT_APPLICABLE', 'UNAVAILABLE', 'AVAILABLE'))",
            "TEXT",
            "REAL",
            "INTEGER",
            "INTEGER",
            "REAL",
            "REAL"
        };
        bool started = false;
        for (int i = 0; i < ArraySize(columnNames); i++) {
            if (isAlert && !started) {
                bool exists = false;
                if (!hasColumn(fromDatabaseHandle, fromTableName, columnNames[i], exists, logger)) {
                    return false;
                }

                if (exists) {
                    continue;
                }

                if (!DatabaseTransactionBegin(fromDatabaseHandle)) {
                    logger.error(__FUNCTION__, StringFormat("DatabaseTransactionBegin failed. error=%d", GetLastError()));

                    return false;
                }

                started = true;
            }

            if (!ensureColumn(fromDatabaseHandle, fromTableName, columnNames[i], columnDefinitions[i], logger)) {
                if (started) {
                    DatabaseTransactionRollback(fromDatabaseHandle);
                }

                return false;
            }
        }

        if (started && !DatabaseTransactionCommit(fromDatabaseHandle)) {
            logger.error(__FUNCTION__, StringFormat("DatabaseTransactionCommit failed. error=%d", GetLastError()));
            DatabaseTransactionRollback(fromDatabaseHandle);

            return false;
        }

        return true;
    }

private:
    /**
     * 列を確認し、存在しない場合だけ追加する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableName 移行対象の固定テーブル名。
     * @param fromColumnName 追加対象列名。
     * @param fromColumnDefinition 型・既定値・制約のSQL定義。
     * @param fromLogger ロガー。
     * @return 列の存在確認または追加に成功した場合true。
     */
    static bool ensureColumn(
        const int fromDatabaseHandle,
        const string fromTableName,
        const string fromColumnName,
        const string fromColumnDefinition,
        Logger &fromLogger
    ) {
        bool hasColumnValue = false;

        if (!hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnValue,
                fromLogger)) {
            return false;
        }

        if (hasColumnValue) {
            return true;
        }

        string sql = "ALTER TABLE " + fromTableName + " ADD COLUMN ";
        sql += fromColumnName + " " + fromColumnDefinition;
        ResetLastError();

        if (DatabaseExecute(fromDatabaseHandle, sql)) {
            fromLogger.info(
                __FUNCTION__,
                "Parent wave column added. table=" + fromTableName
                    + " column=" + fromColumnName
            );

            return true;
        }

        int alterErrorCode = GetLastError();
        bool hasColumnAfterFailure = false;

        if (hasColumn(
                fromDatabaseHandle,
                fromTableName,
                fromColumnName,
                hasColumnAfterFailure,
                fromLogger) && hasColumnAfterFailure) {
            return true;
        }

        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "ALTER TABLE failed. table=%s column=%s error=%d",
                fromTableName,
                fromColumnName,
                alterErrorCode
            )
        );

        return false;
    }

    /**
     * 時間足テーブルに指定列が存在するか確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableName 確認対象の固定テーブル名。
     * @param fromColumnName 確認対象列名。
     * @param fromHasColumn 存在する場合trueを設定する。
     * @param fromLogger ロガー。
     * @return テーブル情報の取得に成功した場合true。
     */
    static bool hasColumn(
        const int fromDatabaseHandle,
        const string fromTableName,
        const string fromColumnName,
        bool &fromHasColumn,
        Logger &fromLogger
    ) {
        fromHasColumn = false;
        ResetLastError();
        int requestHandle = DatabasePrepare(
            fromDatabaseHandle,
            "PRAGMA table_info(" + fromTableName + ")"
        );

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        while (true) {
            ResetLastError();

            if (!DatabaseRead(requestHandle)) {
                int readErrorCode = GetLastError();
                DatabaseFinalize(requestHandle);

                if (readErrorCode == ERR_DATABASE_NO_MORE_DATA) {
                    return true;
                }

                fromLogger.error(
                    __FUNCTION__,
                    StringFormat("DatabaseRead failed. error=%d", readErrorCode)
                );

                return false;
            }

            string columnName = "";
            ResetLastError();

            if (!DatabaseColumnText(requestHandle, 1, columnName)) {
                int columnErrorCode = GetLastError();
                DatabaseFinalize(requestHandle);
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "DatabaseColumnText failed. error=%d",
                        columnErrorCode
                    )
                );

                return false;
            }

            if (columnName == fromColumnName) {
                DatabaseFinalize(requestHandle);
                fromHasColumn = true;

                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH
