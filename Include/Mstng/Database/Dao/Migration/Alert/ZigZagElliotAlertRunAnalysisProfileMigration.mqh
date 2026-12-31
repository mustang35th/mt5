//+------------------------------------------------------------------+
//|                 ZigZagElliotAlertRunAnalysisProfileMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH
#define MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存Runテーブルへ分析Profile列を非破壊で追加するクラス。
 *
 * 既存行は空文字のLegacyデータとして保持し、推測による補完を行わない。
 */
class ZigZagElliotAlertRunAnalysisProfileMigration {
public:
    /**
     * 分析Profile文字列列とSHA-256列の存在を保証する。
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

        string columnNames[] = {"analysis_input_text", "analysis_input_hash"};
        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, "zigzag_elliot_alert_runs",
                columnNames, complete, logger)) {
            return false;
        }

        if (complete) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_alert_runs",
                "analysis profile migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        string columnDefinitions[] = {"TEXT NOT NULL DEFAULT ''", "TEXT NOT NULL DEFAULT ''"};
        if (!ZigZagElliotColumnMigration::ensureColumns(fromDatabaseHandle, "zigzag_elliot_alert_runs",
                columnNames, columnDefinitions, "Run analysis profile", logger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH
