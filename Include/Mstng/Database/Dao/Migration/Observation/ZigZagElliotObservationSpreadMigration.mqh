//+------------------------------------------------------------------+
//|                       ZigZagElliotObservationSpreadMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存Observationテーブルへスプレッド列を非破壊で追加するクラス。
 *
 * 既存行はNULLの未記録データとして保持し、推測による補完を行わない。
 */
class ZigZagElliotObservationSpreadMigration {
public:
    /**
     * 観測取得時点のスプレッド列の存在を保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(const int fromDatabaseHandle) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        bool hasSpreadColumn = false;

        if (!hasColumn(fromDatabaseHandle, hasSpreadColumn, logger)) {
            return false;
        }

        if (hasSpreadColumn) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_observations",
                "observation spread migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        if (!ensureColumn(fromDatabaseHandle, logger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }

private:
    /**
     * スプレッド列が存在しない場合だけ追加する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromLogger ロガー。
     * @return 列の存在確認または追加に成功した場合true。
     */
    static bool ensureColumn(
        const int fromDatabaseHandle,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, "zigzag_elliot_observations",
            "spread_pips", "REAL CHECK(spread_pips IS NULL OR spread_pips >= 0)",
            "Observation spread", fromLogger);
    }

    /**
     * Observationテーブルにスプレッド列が存在するか確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromHasColumn 存在する場合trueを設定する。
     * @param fromLogger ロガー。
     * @return テーブル情報の取得に成功した場合true。
     */
    static bool hasColumn(
        const int fromDatabaseHandle,
        bool &fromHasColumn,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, "zigzag_elliot_observations",
            "spread_pips", fromHasColumn, fromLogger);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH
