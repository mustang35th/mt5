//+------------------------------------------------------------------+
//|            ZigZagElliotObservationPreviousMotiveSubMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_PREVIOUS_MOTIVE_SUB_MIGRATION_MQH
#define MSTNG_ZZE_OBSERVATION_PREVIOUS_MOTIVE_SUB_MIGRATION_MQH

#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M5時間足別観測へ直前推進波の副次波番号を追加する。
 *
 * 呼出元のスキーマ準備トランザクション内で実行し、既存行はNULLのまま保持する。
 */
class ZigZagElliotObservationPreviousMotiveSubMigration {
public:
    /**
     * 列が存在しない場合だけ追加する。独自のトランザクションは開始しない。
     *
     * @param fromDatabaseHandle 用途検査済みのM5データベースハンドル。
     * @return 列の存在確認または追加に成功した場合true。
     */
    static bool execute(const int fromDatabaseHandle) {
        Logger logger;
        logger.setLevel(LOG_INFO);

        if (fromDatabaseHandle == INVALID_HANDLE) {
            logger.error(__FUNCTION__, "databaseHandle is INVALID_HANDLE.");
            return false;
        }

        bool hasColumn = false;
        if (!ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, "zigzag_elliot_observation_timeframes",
                "previous_motive_sub_elliot_index", hasColumn, logger)) {
            return false;
        }

        if (hasColumn) {
            return true;
        }

        string sql = "ALTER TABLE zigzag_elliot_observation_timeframes ";
        sql += "ADD COLUMN previous_motive_sub_elliot_index INTEGER ";
        sql += "CHECK(previous_motive_sub_elliot_index IS NULL ";
        sql += "OR previous_motive_sub_elliot_index IN (0, 1, 3))";

        ResetLastError();
        if (!DatabaseExecute(fromDatabaseHandle, sql)) {
            logger.error(__FUNCTION__, StringFormat("previous motive sub migration failed. error=%d", GetLastError()));
            return false;
        }

        logger.info(__FUNCTION__, "M5 previous motive sub Elliott column added; historical rows remain NULL.");

        return true;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_PREVIOUS_MOTIVE_SUB_MIGRATION_MQH
