//+------------------------------------------------------------------+
//|                     ZigZagElliotAlertW1ConfirmationMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_ALERT_W1_CONFIRMATION_MIGRATION_MQH
#define MSTNG_ZZE_ALERT_W1_CONFIRMATION_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotAlertDecisionColumns.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存アラートテーブルへW1確認診断列を非破壊で追加するクラス。
 *
 * 既存行はW1確認導入前のデータとして保持し、推測による補完を行わない。
 */
class ZigZagElliotAlertW1ConfirmationMigration {
public:
    /**
     * W1確認診断列の存在を保証する。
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
        if (!ZigZagElliotAlertDecisionColumns::loadW1(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Alert W1 confirmation columns unavailable.");
            return false;
        }

        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, "zigzag_elliot_alerts",
                columnNames, complete, logger)) {
            return false;
        }

        if (complete) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_alerts",
                "W1 confirmation migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        if (!ZigZagElliotAlertDecisionColumns::ensureColumns(fromDatabaseHandle, columnNames,
                columnDefinitions, "Alert W1 confirmation", logger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_ALERT_W1_CONFIRMATION_MIGRATION_MQH
