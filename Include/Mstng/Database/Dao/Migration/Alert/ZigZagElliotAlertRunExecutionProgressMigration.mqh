//+------------------------------------------------------------------+
//|               ZigZagElliotAlertRunExecutionProgressMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_RUN_EXECUTION_PROGRESS_MIGRATION_MQH
#define MSTNG_ZZE_RUN_EXECUTION_PROGRESS_MIGRATION_MQH

#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存Runテーブルへ実行進捗列を非破壊で追加するクラス。
 *
 * 既存行はLEGACYとして保持し、実行進捗を推測して補完しない。
 */
class ZigZagElliotAlertRunExecutionProgressMigration {
public:
    /**
     * Run実行状態と進捗列の存在を保証する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool execute(const int fromDatabaseHandle) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        string columnNames[] = {
            "status",
            "evaluation_started_at",
            "last_completed_h1_bar_time",
            "evaluated_h1_count",
            "saved_alert_count",
            "completed_at",
            "error_text"
        };
        string columnDefinitions[] = {
            "TEXT NOT NULL DEFAULT 'LEGACY'",
            "INTEGER NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0",
            "TEXT NOT NULL DEFAULT ''"
        };

        return ZigZagElliotColumnMigration::migrateColumns(fromDatabaseHandle, "zigzag_elliot_alert_runs",
            columnNames, columnDefinitions, "Run execution progress",
            "execution progress migration write lock", logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_RUN_EXECUTION_PROGRESS_MIGRATION_MQH
