//+------------------------------------------------------------------+
//|                      ZigZagElliotAlertPriceMovementMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH
#define MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotPriceMovementColumns.mqh>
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

        string columnNames[];
        string columnDefinitions[];
        if (!ZigZagElliotPriceMovementColumns::load(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Price movement columns unavailable.");

            return false;
        }

        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, fromTableName,
                columnNames, complete, logger)) {
            return false;
        }

        if (complete) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, fromTableName,
                "alert price movement migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        for (int i = 0; i < ArraySize(columnNames); i++) {
            if (!ensureColumn(
                    fromDatabaseHandle,
                    fromTableName,
                    columnNames[i],
                    columnDefinitions[i],
                    logger)) {
                SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

                return false;
            }
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }

private:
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
};

#endif // MSTNG_ZZE_ALERT_PRICE_MOVEMENT_MIGRATION_MQH
