//+------------------------------------------------------------------+
//|               ZigZagElliotAlertH1DirectionAlignmentMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_ALERT_H1_DIRECTION_ALIGNMENT_MIGRATION_MQH
#define MSTNG_ZZE_ALERT_H1_DIRECTION_ALIGNMENT_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteTransaction.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotAlertDecisionColumns.mqh>
#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 既存アラートテーブルのH1方向一致診断スキーマを移行するクラス。
 *
 * 診断列の追加とCHECK制約の拡張を非破壊で行い、
 * 既存行に対して推測による補完を行わない。
 */
class ZigZagElliotAlertH1DirectionAlignmentMigration {
public:
    /**
     * H1方向一致診断列と現行CHECK制約の存在を保証する。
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
        if (!ZigZagElliotAlertDecisionColumns::loadH1(columnNames, columnDefinitions)) {
            logger.error(__FUNCTION__, "Alert H1 direction alignment columns unavailable.");
            return false;
        }

        bool complete = false;
        if (!ZigZagElliotColumnMigration::hasAllColumns(fromDatabaseHandle, "zigzag_elliot_alerts",
                columnNames, complete, logger)) {
            return false;
        }

        if (complete) {
            bool hasCurrentConstraintsValue = false;

            if (!hasCurrentConstraints(
                    fromDatabaseHandle,
                    hasCurrentConstraintsValue,
                    logger
                )) {
                return false;
            }

            if (hasCurrentConstraintsValue) {
                return true;
            }
        }

        if (!SqliteTransaction::beginMigration(fromDatabaseHandle, "zigzag_elliot_alerts",
                "H1 direction alignment migration write lock", logger, __FUNCTION__)) {
            return false;
        }

        if (!ZigZagElliotAlertDecisionColumns::ensureColumns(fromDatabaseHandle, columnNames,
                columnDefinitions, "Alert H1 direction alignment", logger)
                || !ensureCurrentConstraints(fromDatabaseHandle, logger)) {
            SqliteTransaction::rollback(fromDatabaseHandle, logger, __FUNCTION__);

            return false;
        }

        return SqliteTransaction::commitMigration(fromDatabaseHandle, logger, __FUNCTION__);
    }

private:
    /**
     * SQLを直接実行する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromSql 実行するSQL。
     * @param fromOperationName ログ用の操作名。
     * @param fromLogger ロガー。
     * @return 実行に成功した場合true。
     */
    static bool executeSql(
        const int fromDatabaseHandle,
        const string fromSql,
        const string fromOperationName,
        Logger &fromLogger
    ) {
        return SqliteExecutor::executeSql(fromDatabaseHandle, fromSql, fromOperationName, fromLogger, __FUNCTION__);
    }

    /**
     * H1方向一致モードと状態のCHECK制約を現行定義へ移行する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromLogger ロガー。
     * @return 移行または存在確認に成功した場合true。
     */
    static bool ensureCurrentConstraints(
        const int fromDatabaseHandle,
        Logger &fromLogger
    ) {
        string tableSql = "";

        if (!readTableSql(fromDatabaseHandle, tableSql, fromLogger)) {
            return false;
        }

        if (StringFind(
                tableSql,
                "'W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED'"
            ) < 0
                && !replaceConstraintColumn(
                    fromDatabaseHandle,
                    "h1_direction_alignment_mode",
                    "h1_direction_alignment_mode_v5",
                    ZigZagElliotAlertDecisionColumns::createModeColumnDefinition(
                        "h1_direction_alignment_mode_v5"
                    ),
                    fromLogger
                )) {
            return false;
        }

        bool isStateCurrent = StringFind(
            tableSql,
            "'EMA200_FALLBACK_BUY'"
        ) >= 0 && StringFind(
            tableSql,
            "'EMA200_FALLBACK_SELL'"
        ) >= 0 && StringFind(
            tableSql,
            "'MN1_EMA200_MISMATCH'"
        ) >= 0;

        if (!isStateCurrent
                && !replaceConstraintColumn(
                    fromDatabaseHandle,
                    "h1_direction_alignment_state",
                    "h1_direction_alignment_state_v5",
                    ZigZagElliotAlertDecisionColumns::createStateColumnDefinition(
                        "h1_direction_alignment_state_v5"
                    ),
                    fromLogger
                )) {
            return false;
        }

        bool hasCurrentConstraintsValue = false;

        return hasCurrentConstraints(
            fromDatabaseHandle,
            hasCurrentConstraintsValue,
            fromLogger
        ) && hasCurrentConstraintsValue;
    }

    /**
     * CHECK制約を保持する列を現行定義の列へ非破壊で置き換える。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromColumnName 置換対象列名。
     * @param fromTemporaryColumnName 移行用一時列名。
     * @param fromTemporaryColumnDefinition 一時列定義。
     * @param fromLogger ロガー。
     * @return 置換に成功した場合true。
     */
    static bool replaceConstraintColumn(
        const int fromDatabaseHandle,
        const string fromColumnName,
        const string fromTemporaryColumnName,
        const string fromTemporaryColumnDefinition,
        Logger &fromLogger
    ) {
        bool hasTemporaryColumn = false;

        if (!hasColumn(
                fromDatabaseHandle,
                fromTemporaryColumnName,
                hasTemporaryColumn,
                fromLogger
            )) {
            return false;
        }

        if (hasTemporaryColumn) {
            fromLogger.error(
                __FUNCTION__,
                "Temporary migration column already exists. column="
                    + fromTemporaryColumnName
            );

            return false;
        }

        string sql = "ALTER TABLE zigzag_elliot_alerts ADD COLUMN ";
        sql += fromTemporaryColumnName + " ";
        sql += fromTemporaryColumnDefinition;

        if (!executeSql(
                fromDatabaseHandle,
                sql,
                "H1 direction alignment constraint column add",
                fromLogger
            )) {
            return false;
        }

        sql = "UPDATE zigzag_elliot_alerts SET ";
        sql += fromTemporaryColumnName + " = " + fromColumnName;

        if (!executeSql(
                fromDatabaseHandle,
                sql,
                "H1 direction alignment constraint value copy",
                fromLogger
            )) {
            return false;
        }

        sql = "ALTER TABLE zigzag_elliot_alerts DROP COLUMN ";
        sql += fromColumnName;

        if (!executeSql(
                fromDatabaseHandle,
                sql,
                "H1 direction alignment old constraint column drop",
                fromLogger
            )) {
            return false;
        }

        sql = "ALTER TABLE zigzag_elliot_alerts RENAME COLUMN ";
        sql += fromTemporaryColumnName + " TO " + fromColumnName;

        if (!executeSql(
                fromDatabaseHandle,
                sql,
                "H1 direction alignment constraint column rename",
                fromLogger
            )) {
            return false;
        }

        fromLogger.info(
            __FUNCTION__,
            "Alert H1 direction alignment CHECK expanded. column="
                + fromColumnName
        );

        return true;
    }

    /**
     * H1方向一致モードと状態のCHECK制約が現行定義か確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromHasCurrentConstraints 現行定義の場合trueを設定する。
     * @param fromLogger ロガー。
     * @return 確認処理に成功した場合true。
     */
    static bool hasCurrentConstraints(
        const int fromDatabaseHandle,
        bool &fromHasCurrentConstraints,
        Logger &fromLogger
    ) {
        fromHasCurrentConstraints = false;
        string tableSql = "";

        if (!readTableSql(fromDatabaseHandle, tableSql, fromLogger)) {
            return false;
        }

        fromHasCurrentConstraints = StringFind(
            tableSql,
            "'W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED'"
        ) >= 0 && StringFind(
            tableSql,
            "'EMA200_FALLBACK_BUY'"
        ) >= 0 && StringFind(
            tableSql,
            "'EMA200_FALLBACK_SELL'"
        ) >= 0 && StringFind(
            tableSql,
            "'MN1_EMA200_MISMATCH'"
        ) >= 0;

        return true;
    }

    /**
     * sqlite_masterからアラートテーブル定義を取得する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromTableSql テーブル定義SQLの格納先。
     * @param fromLogger ロガー。
     * @return 取得に成功した場合true。
     */
    static bool readTableSql(
        const int fromDatabaseHandle,
        string &fromTableSql,
        Logger &fromLogger
    ) {
        fromTableSql = "";

        string sql = "SELECT sql FROM sqlite_master ";
        sql += "WHERE type = 'table' ";
        sql += "AND name = 'zigzag_elliot_alerts'";

        ResetLastError();
        int requestHandle = DatabasePrepare(fromDatabaseHandle, sql);

        if (requestHandle == INVALID_HANDLE) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseRead(requestHandle)) {
            int readErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "DatabaseRead failed. error=%d",
                    readErrorCode
                )
            );

            return false;
        }

        ResetLastError();

        if (!DatabaseColumnText(requestHandle, 0, fromTableSql)) {
            int columnErrorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "DatabaseColumnText failed. error=%d",
                    columnErrorCode
                )
            );

            return false;
        }

        DatabaseFinalize(requestHandle);

        return true;
    }

    /**
     * アラートテーブルに指定列が存在するか確認する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     * @param fromColumnName 列名。
     * @param fromHasColumn 存在する場合trueを設定する出力値。
     * @param fromLogger ロガー。
     * @return 確認処理に成功した場合true。
     */
    static bool hasColumn(
        const int fromDatabaseHandle,
        const string fromColumnName,
        bool &fromHasColumn,
        Logger &fromLogger
    ) {
        return ZigZagElliotColumnMigration::hasColumn(fromDatabaseHandle, "zigzag_elliot_alerts",
            fromColumnName, fromHasColumn, fromLogger);
    }
};

#endif // MSTNG_ZZE_ALERT_H1_DIRECTION_ALIGNMENT_MIGRATION_MQH
