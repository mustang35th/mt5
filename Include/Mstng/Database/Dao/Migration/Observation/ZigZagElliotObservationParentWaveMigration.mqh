//+------------------------------------------------------------------+
//|                   ZigZagElliotObservationParentWaveMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH

#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotParentWaveColumns.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M5観測と元・補正アラートの時間足テーブルへ親波列を非破壊で追加するクラス。
 *
 * 既存行は未記録のNULLとして保持し、価格履歴からの補完を行わない。
 * M5観測は呼び出し元のトランザクション、アラートは不足列がある場合だけ専用のトランザクションを使う。
 */
class ZigZagElliotObservationParentWaveMigration {
public:
    /**
     * 指定した時間足テーブルに親波12列が存在することを保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableName 追加先の固定テーブル名。省略時はM5観測。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(
        const int fromDatabaseHandle,
        const string fromTableName = "zigzag_elliot_observation_timeframes"
    ) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");

            return false;
        }

        bool isAlert = fromTableName == "zigzag_elliot_alert_timeframes"
            || fromTableName == "zigzag_elliot_alert_corrected_timeframes";
        if (!isAlert && fromTableName != "zigzag_elliot_observation_timeframes") {
            return false;
        }

        string columnNames[];
        string columnDefinitions[];
        if (!ZigZagElliotParentWaveColumns::load(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Parent wave columns unavailable.");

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

        bool started = false;
        for (int i = 0; i < ArraySize(columnNames); i++) {
            if (isAlert && !started) {
                bool exists = false;
                if (!ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, fromTableName,
                    columnNames[i], exists, logger)) {
                    return false;
                }

                if (exists) {
                    continue;
                }

                if (!DatabaseTransactionBegin(fromDatabaseHandle)) {
                    logger.error(__FUNCTION__, StringFormat("DatabaseTransactionBegin failed. error=%d", GetLastError()));

                    return false;
                }

                started = true;
            }

            if (!ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, fromTableName,
                    columnNames[i], columnDefinitions[i], "Parent wave", logger)) {
                if (started) {
                    DatabaseTransactionRollback(fromDatabaseHandle);
                }

                return false;
            }
        }

        if (started && !DatabaseTransactionCommit(fromDatabaseHandle)) {
            logger.error(__FUNCTION__, StringFormat("DatabaseTransactionCommit failed. error=%d", GetLastError()));
            DatabaseTransactionRollback(fromDatabaseHandle);

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_PARENT_WAVE_MIGRATION_MQH
