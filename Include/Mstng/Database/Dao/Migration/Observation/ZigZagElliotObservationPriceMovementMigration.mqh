//+------------------------------------------------------------------+
//|                ZigZagElliotObservationPriceMovementMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_PRICE_MOVEMENT_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_PRICE_MOVEMENT_MIGRATION_MQH

#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M5観測の時間足テーブルへ値動き列を非破壊で追加するクラス。
 *
 * 既存行は判定未取得の0値として保持し、価格履歴からの補完を行わない。
 * 呼び出し元のスキーマ準備トランザクション内で実行する。
 */
class ZigZagElliotObservationPriceMovementMigration {
public:
    /**
     * M5観測の時間足テーブルに値動き8列が存在することを保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(
        const int fromDatabaseHandle
    ) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        string tableName = "zigzag_elliot_observation_timeframes";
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
        for (int i = 0; i < ArraySize(columnNames); i++) {
            if (!ensureColumn(
                    fromDatabaseHandle,
                    tableName,
                    columnNames[i],
                    columnDefinitions[i],
                    logger)) {
                return false;
            }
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
        return ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, fromTableName,
            fromColumnName, fromColumnDefinition, "Observation price movement", fromLogger);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_PRICE_MOVEMENT_MIGRATION_MQH
