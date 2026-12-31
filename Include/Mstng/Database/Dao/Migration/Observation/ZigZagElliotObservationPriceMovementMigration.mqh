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
#include <Mstng\Database\Dao\Migration\ZigZagElliotPriceMovementColumns.mqh>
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
        string columnNames[];
        string columnDefinitions[];
        if (!ZigZagElliotPriceMovementColumns::load(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Price movement columns unavailable.");

            return false;
        }

        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, tableName,
                columnNames, complete, logger)) {
            return false;
        }

        if (complete) {
            return true;
        }

        return ZigZagElliotColumnMigration::ensureColumns(fromDatabaseHandle, tableName,
            columnNames, columnDefinitions, "Observation price movement", logger);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_PRICE_MOVEMENT_MIGRATION_MQH
