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

        string columns[] = {"analysis_input_text", "analysis_input_hash"};
        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, "zigzag_elliot_alert_runs",
                columns, complete, logger)) {
            return false;
        }

        if (complete) {
            return true;
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_alert_runs",
                "analysis profile migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        if (!ensureColumn(
                fromDatabaseHandle,
                "analysis_input_text",
                logger
            )) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        if (!ensureColumn(
                fromDatabaseHandle,
                "analysis_input_hash",
                logger
            )) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }

private:
    /**
     * 指定列が存在しない場合だけ追加する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromColumnName 追加対象列名。
     * @param fromLogger ロガー。
     * @return 列の存在確認または追加に成功した場合true。
     */
    static bool ensureColumn(
        const int fromDatabaseHandle,
        const string fromColumnName,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, "zigzag_elliot_alert_runs",
            fromColumnName, "TEXT NOT NULL DEFAULT ''", "Run analysis profile", fromLogger);
    }
};

#endif // MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH
