//+------------------------------------------------------------------+
//|                      ZigZagElliotAlertPriceMovementMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH
#define MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常分析・補正後分析の時間足テーブルへ値動き列を非破壊で追加するクラス。
 *
 * 既存行は判定未取得の0値として保持し、価格履歴からの補完を行わない。
 */
class ZigZagElliotAlertPriceMovementMigration {
public:
    /**
     * 固定候補の時間足テーブルに値動き8列が存在することを保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableName 通常分析または補正後分析の時間足テーブル名。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(
        const int fromDatabaseHandle,
        const string fromTableName
    ) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        if (fromTableName != "zigzag_elliot_alert_timeframes"
                && fromTableName != "zigzag_elliot_alert_corrected_timeframes") {
            logger.error(__FUNCTION__, "unsupported timeframe table name.");

            return false;
        }

        string columnNames[] = {
            "is_price_movement_valid",
            "price_movement_level",
            "price_movement_average_range_pips",
            "price_movement_reference_atr_pips",
            "price_movement_activity_ratio",
            "is_price_movement_spread_valid",
            "price_movement_range_spread_ratio",
            "price_movement_reference_bar_time"
        };
        string columnDefinitions[] = {
            "INTEGER NOT NULL DEFAULT 0 CHECK(is_price_movement_valid IN (0, 1))",
            "INTEGER NOT NULL DEFAULT 0 CHECK(price_movement_level IN (0, 1, 2, 3))",
            "REAL NOT NULL DEFAULT 0",
            "REAL NOT NULL DEFAULT 0",
            "REAL NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0 CHECK(is_price_movement_spread_valid IN (0, 1))",
            "REAL NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0"
        };
        bool hasAllColumns = true;

        for (int i = 0; i < ArraySize(columnNames); i++) {
            bool hasColumnValue = false;
            if (!hasColumn(
                    fromDatabaseHandle,
                    fromTableName,
                    columnNames[i],
                    hasColumnValue,
                    logger)) {
                return false;
            }

            if (!hasColumnValue) {
                hasAllColumns = false;
            }
        }

        if (hasAllColumns) {
            return true;
        }

        if (!SqliteTransaction::begin(fromDatabaseHandle, logger, __FUNCTION__)) {
            return false;
        }

        if (!executeSql(
                fromDatabaseHandle,
                "UPDATE " + fromTableName + " SET id = id WHERE 0",
                "alert price movement migration write lock",
                logger)) {
            rollback(fromDatabaseHandle, logger);

            return false;
        }

        for (int i = 0; i < ArraySize(columnNames); i++) {
            if (!ensureColumn(
                    fromDatabaseHandle,
                    fromTableName,
                    columnNames[i],
                    columnDefinitions[i],
                    logger)) {
                rollback(fromDatabaseHandle, logger);

                return false;
            }
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }

private:
    /**
     * SQLを直接実行する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromSql 実行SQL。
     * @param fromOperationName 操作名。
     * @param fromLogger ロガー。
     * @return 実行に成功した場合true。
     */
    static bool executeSql(
        const int fromDatabaseHandle,
        const string fromSql,
        const string fromOperationName,
        Logger &fromLogger
    ) {
        return SqliteExecutor::executeSql(fromDatabaseHandle, fromSql, fromOperationName, fromLogger, __FUNCTION__);
    }

    /**
     * 移行トランザクションをロールバックする。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromLogger ロガー。
     */
    static void rollback(
        const int fromDatabaseHandle,
        Logger &fromLogger
    ) {
        SqliteTransaction::rollback(fromDatabaseHandle, fromLogger, __FUNCTION__);
    }

    /**
     * 書き込みロック取得後に列を再確認し、存在しない場合だけ追加する。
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
        return ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, fromTableName,
            fromColumnName, fromColumnDefinition, "Alert price movement", fromLogger);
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
        return ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, fromTableName,
            fromColumnName, fromHasColumn, fromLogger);
    }
};

#endif // MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH
