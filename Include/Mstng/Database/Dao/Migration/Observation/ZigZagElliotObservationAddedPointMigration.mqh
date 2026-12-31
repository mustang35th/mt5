//+------------------------------------------------------------------+
//|                   ZigZagElliotObservationAddedPointMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存の時間足別Observationテーブルへ最新補完ポイント列を追加するクラス。
 *
 * 既存行はNULLの未記録データとして保持し、推測による補完を行わない。
 */
class ZigZagElliotObservationAddedPointMigration {
public:
    /**
     * 最新ポイントの補完ポイント列の存在を保証する。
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

        bool hasAddedPointColumn = false;

        if (!hasColumn(fromDatabaseHandle, hasAddedPointColumn, logger)) {
            return false;
        }

        if (hasAddedPointColumn) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
                "observation added point migration write lock", logger, __FUNCTION__)) {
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
     * 最新補完ポイント列が存在しない場合だけ追加する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromLogger ロガー。
     * @return 列の存在確認または追加に成功した場合true。
     */
    static bool ensureColumn(
        const int fromDatabaseHandle,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
            "latest_point_is_added", "INTEGER CHECK(latest_point_is_added IS NULL OR latest_point_is_added IN (0, 1))",
            "Observation latest point is-added", fromLogger);
    }

    /**
     * 時間足別Observationテーブルに最新補完ポイント列が存在するか確認する。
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
        return ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
            "latest_point_is_added", fromHasColumn, fromLogger);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH
