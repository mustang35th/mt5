//+------------------------------------------------------------------+
//|                   ZigZagElliotObservationAddedPointMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH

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

        return ZigZagElliotColumnMigration::migrateSingleColumn(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
            "latest_point_is_added", "INTEGER CHECK(latest_point_is_added IS NULL OR latest_point_is_added IN (0, 1))",
            "Observation latest point is-added",
            "observation added point migration write lock", logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_ADDED_POINT_MIGRATION_MQH
