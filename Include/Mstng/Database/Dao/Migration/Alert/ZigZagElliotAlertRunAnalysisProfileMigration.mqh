//+------------------------------------------------------------------+
//|                 ZigZagElliotAlertRunAnalysisProfileMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH
#define MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH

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

        string columnNames[] = {"analysis_input_text", "analysis_input_hash"};
        string columnDefinitions[] = {"TEXT NOT NULL DEFAULT ''", "TEXT NOT NULL DEFAULT ''"};

        return ZigZagElliotColumnMigration::migrateColumns(fromDatabaseHandle, "zigzag_elliot_alert_runs",
            columnNames, columnDefinitions, "Run analysis profile",
            "analysis profile migration write lock", logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZZE_RUN_PROFILE_MIGRATION_MQH
