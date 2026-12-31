//+------------------------------------------------------------------+
//|                 ZigZagElliotObservationPointDetailsMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotPointDetailColumns.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存の時間足別Observationテーブルへ最新ポイント詳細列を追加するクラス。
 *
 * 既存行はNULLの未記録データとして保持し、推測による補完を行わない。
 */
class ZigZagElliotObservationPointDetailsMigration {
public:
    /**
     * 最新ポイント詳細列の存在を保証する。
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

        string columnNames[];
        string columnDefinitions[];
        if (!ZigZagElliotPointDetailColumns::load(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Point detail columns unavailable.");
            return false;
        }
        bool hasAllColumnsValue = false;

        if (!hasAllColumns(
                fromDatabaseHandle,
                columnNames,
                hasAllColumnsValue,
                logger
            )) {
            return false;
        }

        if (hasAllColumnsValue) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
                "observation point details migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        if (!ZigZagElliotColumnMigration::ensureColumns(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
                columnNames, columnDefinitions, "Observation point detail", logger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }
private:
    /**
     * 全対象列が存在するか確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromColumnNames 確認対象列名配列。
     * @param fromHasAllColumns 全列が存在する場合trueを設定する。
     * @param fromLogger ロガー。
     * @return テーブル情報の取得に成功した場合true。
     */
    static bool hasAllColumns(
        const int fromDatabaseHandle,
        string &fromColumnNames[],
        bool &fromHasAllColumns,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
            fromColumnNames, fromHasAllColumns, fromLogger);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH
