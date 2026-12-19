//+------------------------------------------------------------------+
//|                               ZigZagElliotAlertCorrectionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_CORRECTION_DAO_MQH
#define MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_CORRECTION_DAO_MQH

#include <Mstng\Database\Core\SqliteInsertBuilder.mqh>
#include <Mstng\Database\Dao\Migration\Alert\ZigZagElliotAlertCorrectionTimeFrameMigration.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertCorrectionEntity.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertCorrectionMapper.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * アラートの補正比較情報を親と1対1で保存するDAO。
 *
 * トランザクションと構造検証はアラート保存サービスが管理する。
 */
class ZigZagElliotAlertCorrectionDao {
public:
    /**
     * 保存先ハンドルを指定する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     */
    ZigZagElliotAlertCorrectionDao(const int fromDatabaseHandle) {
        this.databaseHandle = fromDatabaseHandle;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 補正メタ情報テーブルを追加する。既存アラートは変更しない。
     *
     * @return 作成または存在確認に成功した場合true。
     */
    bool createTable() {
        string sql = "CREATE TABLE IF NOT EXISTS zigzag_elliot_alert_corrections (";
        sql += "alert_id INTEGER PRIMARY KEY CHECK(alert_id > 0),";
        sql += "correction_status TEXT NOT NULL CHECK(correction_status IN ('NONE', 'APPLIED')),";
        sql += "correction_time_frame INTEGER NOT NULL CHECK(correction_time_frame IN (0, 15, 16385, 16388, 16408)),";
        sql += "original_direction TEXT NOT NULL CHECK(original_direction IN ('', 'BUY', 'SELL')),";
        sql += "corrected_direction TEXT NOT NULL CHECK(corrected_direction IN ('', 'BUY', 'SELL')),";
        sql += "selected_analysis TEXT NOT NULL CHECK(selected_analysis IN ('ORIGINAL', 'CORRECTED')),";
        sql += "selected_alert_text TEXT NOT NULL,";
        sql += "selected_current_elliot_label TEXT NOT NULL,";
        sql += "selected_wave_summary_text TEXT NOT NULL,";
        sql += "reference_price REAL NOT NULL,";
        sql += "is_selected_stop_loss_available INTEGER NOT NULL CHECK(is_selected_stop_loss_available IN (0, 1)),";
        sql += "selected_stop_loss REAL NOT NULL,";
        sql += "selected_risk_pips REAL NOT NULL,";
        sql += "original_lc0 REAL NOT NULL,";
        sql += "original_lc5 REAL NOT NULL,";
        sql += "original_lc10 REAL NOT NULL,";
        sql += "original_lc15 REAL NOT NULL,";
        sql += "original_loss_cut_diff_pips REAL NOT NULL,";
        sql += "original_loss_cut_diff_jpy REAL NOT NULL,";
        sql += "corrected_lc0 REAL NOT NULL,";
        sql += "corrected_lc5 REAL NOT NULL,";
        sql += "corrected_lc10 REAL NOT NULL,";
        sql += "corrected_lc15 REAL NOT NULL,";
        sql += "corrected_loss_cut_diff_pips REAL NOT NULL,";
        sql += "corrected_loss_cut_diff_jpy REAL NOT NULL,";
        sql += "corrected_reference_point_time INTEGER NOT NULL CHECK(corrected_reference_point_time >= 0),";
        sql += "original_analysis_text TEXT NOT NULL,";
        sql += "corrected_analysis_text TEXT NOT NULL,";
        sql += "corrected_elliot_csv_text TEXT NOT NULL,";
        sql += "comparison_hash TEXT NOT NULL,";
        sql += "created_at INTEGER NOT NULL,";
        sql += "created_at_text TEXT NOT NULL,";
        sql += "FOREIGN KEY(alert_id) REFERENCES zigzag_elliot_alerts(id) ON DELETE CASCADE,";
        sql += "CHECK((correction_status = 'NONE' AND correction_time_frame = 0 ";
        sql += "AND original_direction = '' AND corrected_direction = '' ";
        sql += "AND selected_analysis = 'ORIGINAL' AND selected_stop_loss = original_lc5 ";
        sql += "AND corrected_lc0 = 0 AND corrected_lc5 = 0 AND corrected_lc10 = 0 ";
        sql += "AND corrected_lc15 = 0 AND corrected_loss_cut_diff_pips = 0 ";
        sql += "AND corrected_loss_cut_diff_jpy = 0 AND corrected_reference_point_time = 0 ";
        sql += "AND corrected_analysis_text = '' AND corrected_elliot_csv_text = '') ";
        sql += "OR (correction_status = 'APPLIED' AND correction_time_frame IN (15, 16385, 16388, 16408) ";
        sql += "AND original_direction IN ('BUY', 'SELL') AND corrected_direction IN ('BUY', 'SELL') ";
        sql += "AND original_direction <> corrected_direction AND selected_analysis = 'CORRECTED' ";
        sql += "AND selected_stop_loss = corrected_lc5 AND corrected_reference_point_time > 0))";
        sql += ")";

        if (this.databaseHandle == INVALID_HANDLE) {
            return false;
        }

        ResetLastError();
        if (!DatabaseExecute(this.databaseHandle, sql)) {
            this.logger.error(__FUNCTION__, StringFormat(
                "create correction table failed. error=%d", GetLastError()
            ));
            return false;
        }

        return ZigZagElliotAlertCorrectionTimeFrameMigration::execute(this.databaseHandle);
    }

    /**
     * 採番済みアラートへ補正比較情報を保存する。
     *
     * 重複更新は行わず、親の重複は保存サービスで先に判定する。
     *
     * @param fromEntity 保存対象の補正比較情報。
     * @return 保存成功時true。
     */
    bool insert(ZigZagElliotAlertCorrectionEntity &fromEntity) {
        if (this.databaseHandle == INVALID_HANDLE || fromEntity.alertId <= 0) {
            return false;
        }

        string columns = ZigZagElliotAlertCorrectionMapper::getInsertColumns();
        string sql = SqliteInsertBuilder::build("zigzag_elliot_alert_corrections", columns);

        ResetLastError();
        int requestHandle = DatabasePrepare(this.databaseHandle, sql);
        if (requestHandle == INVALID_HANDLE) {
            this.logger.error(__FUNCTION__, StringFormat(
                "DatabasePrepare failed. error=%d", GetLastError()
            ));
            return false;
        }

        bool isBound = ZigZagElliotAlertCorrectionMapper::bindEntity(requestHandle, fromEntity);
        if (!isBound) {
            int errorCode = GetLastError();
            DatabaseFinalize(requestHandle);
            this.logger.error(__FUNCTION__, StringFormat(
                "DatabaseBind failed. error=%d", errorCode
            ));
            return false;
        }

        ResetLastError();
        bool isRead = DatabaseRead(requestHandle);
        int errorCode = GetLastError();
        DatabaseFinalize(requestHandle);
        if (!isRead && errorCode != ERR_DATABASE_NO_MORE_DATA) {
            this.logger.error(__FUNCTION__, StringFormat(
                "insert correction failed. error=%d", errorCode
            ));
            return false;
        }

        return true;
    }

private:
    /** データベースハンドル。 */
    int databaseHandle;

    /** ロガー。 */
    Logger logger;

};

#endif // MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_CORRECTION_DAO_MQH
