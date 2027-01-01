//+------------------------------------------------------------------+
//|                 ZigZagElliotObservationPointDetailsMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH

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

        string columnNames[];
        string columnDefinitions[];
        if (!ZigZagElliotPointDetailColumns::load(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Point detail columns unavailable.");

            return false;
        }

        return ZigZagElliotColumnMigration::migrateColumns(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
            columnNames, columnDefinitions, "Observation point detail",
            "observation point details migration write lock", logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_POINT_DETAILS_MIGRATION_MQH
