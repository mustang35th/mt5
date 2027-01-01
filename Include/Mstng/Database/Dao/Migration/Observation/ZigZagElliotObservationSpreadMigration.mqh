//+------------------------------------------------------------------+
//|                       ZigZagElliotObservationSpreadMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH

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

        return ZigZagElliotColumnMigration::migrateSingleColumn(fromDatabaseHandle, "zigzag_elliot_observations",
            "spread_pips", "REAL CHECK(spread_pips IS NULL OR spread_pips >= 0)",
            "Observation spread",
            "observation spread migration write lock", logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_SPREAD_MIGRATION_MQH
