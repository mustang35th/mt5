//+------------------------------------------------------------------+
//|                                ZigZagElliotAlertTimeFrameDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_DAO_MQH
#define MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_DAO_MQH

#include <Mstng\Database\Core\SqliteConnectionCheck.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteInsertBuilder.mqh>
#include <Mstng\Database\Dao\Migration\Alert\ZigZagElliotAlertPriceMovementMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationParentWaveMigration.mqh>
#include <Mstng\Database\Dao\ZigZagElliotTimeFrameColumns.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertTimeFrameEntity.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertTimeFrameMapper.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * ZigZagElliotアラートの時間足別分析をSQLiteへ保存するDAO。
 */
class ZigZagElliotAlertTimeFrameDao {
public:
    /**
     * 使用するデータベースハンドルを指定して初期化する。
     *
     * @param fromDatabaseHandle データベースハンドル。
     * @param fromCorrectedAnalysis 補正後専用テーブルを使用する場合true。
     */
    ZigZagElliotAlertTimeFrameDao(
        const int fromDatabaseHandle,
        const bool fromCorrectedAnalysis = false
    ) {
        this.tableName = "zigzag_elliot_alert_timeframes";
        this.parentTableName = "zigzag_elliot_alerts";
        if (fromCorrectedAnalysis) {
            this.tableName = "zigzag_elliot_alert_corrected_timeframes";
            this.parentTableName = "zigzag_elliot_alert_corrections";
        }
        this.databaseHandle = fromDatabaseHandle;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 時間足別分析テーブルとインデックスを作成する。
     *
     * @return 作成または存在確認に成功した場合はtrue。
     */
    bool createTable() {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        string sql = "CREATE TABLE IF NOT EXISTS ";
        sql += this.tableName + " (";
        sql += "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "alert_id INTEGER NOT NULL,";
        sql += "time_frame INTEGER NOT NULL,";
        sql += "time_frame_text TEXT NOT NULL,";
        sql += "time_frame_order INTEGER NOT NULL,";
        sql += "is_current_time_frame INTEGER NOT NULL ";
        sql += "CHECK(is_current_time_frame IN (0, 1)),";
        ZigZagElliotTimeFrameColumns::appendWave(sql);
        sql += "point_count INTEGER NOT NULL,";
        ZigZagElliotTimeFrameColumns::appendLatestWave(sql);
        ZigZagElliotTimeFrameColumns::appendIndicators(sql);
        sql += "is_price_movement_valid INTEGER NOT NULL DEFAULT 0 ";
        sql += "CHECK(is_price_movement_valid IN (0, 1)),";
        sql += "price_movement_level INTEGER NOT NULL DEFAULT 0 ";
        sql += "CHECK(price_movement_level IN (0, 1, 2, 3)),";
        sql += "price_movement_average_range_pips REAL NOT NULL DEFAULT 0,";
        sql += "price_movement_reference_atr_pips REAL NOT NULL DEFAULT 0,";
        sql += "price_movement_activity_ratio REAL NOT NULL DEFAULT 0,";
        sql += "is_price_movement_spread_valid INTEGER NOT NULL DEFAULT 0 ";
        sql += "CHECK(is_price_movement_spread_valid IN (0, 1)),";
        sql += "price_movement_range_spread_ratio REAL NOT NULL DEFAULT 0,";
        sql += "price_movement_reference_bar_time INTEGER NOT NULL DEFAULT 0,";
        ZigZagElliotTimeFrameColumns::appendEma200(sql);
        sql += "raw_csv_text TEXT NOT NULL,";
        sql += "created_at INTEGER NOT NULL,";
        sql += "created_at_text TEXT NOT NULL,";
        sql += "FOREIGN KEY(alert_id) REFERENCES " + this.parentTableName + "(";
        if (this.isCorrectedTable()) {
            sql += "alert_id) ";
        } else {
            sql += "id) ";
        }
        sql += "ON DELETE CASCADE,";
        sql += "UNIQUE(alert_id, time_frame),";
        sql += "UNIQUE(alert_id, time_frame_order)";
        sql += ")";

        if (!this.executeSql(sql, this.tableName + " table")) {
            return false;
        }

        if (!ZigZagElliotAlertPriceMovementMigration::execute(
                this.databaseHandle,
                this.tableName)) {
            return false;
        }

        if (!ZigZagElliotObservationParentWaveMigration::execute(this.databaseHandle, this.tableName)) {
            return false;
        }

        sql = "CREATE INDEX IF NOT EXISTS ";
        sql += "idx_" + this.tableName + "_wave_lookup ";
        sql += "ON " + this.tableName + "(";
        sql += "time_frame, latest_elliot_label, is_wave_motive,";
        sql += " is_wave_uptrend)";

        if (!this.executeSql(sql, "zigzag elliot timeframe wave index")) {
            return false;
        }

        this.logger.info(
            __FUNCTION__,
            this.tableName + " table and index are ready."
        );

        return true;
    }

    /**
     * 時間足別分析を保存する。
     *
     * 保存成功時は時間足別分析IDをfromEntity.idへ設定する。
     *
     * @param fromEntity 保存対象エンティティ。
     * @return 保存に成功した場合はtrue。
     */
    bool insert(ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        fromEntity.id = 0;

        int slot = ZigZagElliotAlertTimeFrameMapper::bindingSlot(fromEntity);
        int requestHandle = this.insertRequests[slot].getHandle();
        if (requestHandle == INVALID_HANDLE) {
            requestHandle = SqliteExecutor::prepareInsert(this.insertRequests[slot], this.databaseHandle,
                this.buildInsertSql(), this.logger, __FUNCTION__);
            if (requestHandle == INVALID_HANDLE) {
                return false;
            }
        }

        ResetLastError();
        bool bound = ZigZagElliotAlertTimeFrameMapper::bindEntity(requestHandle, fromEntity);
        if (!SqliteExecutor::executeBoundInsert(this.insertRequests[slot], bound, this.logger, __FUNCTION__, "insert alert timeframe")) {
            return false;
        }

        return this.getLastInsertId(fromEntity.id);
    }

private:
    /** 親波・比率種別・比率の有無が同じ行だけで共有するINSERT。 */
    SqliteReusableRequest insertRequests[ZZE_ALERT_TF_BINDING_COUNT];

    /** 同じ接続での直前の登録ID取得に使うリクエスト。 */
    SqliteReusableRequest idRequest;

    /** 固定候補から選択した保存テーブル名。 */
    string tableName;

    /** 固定候補から選択した親テーブル名。 */
    string parentTableName;

    /** データベースハンドル。 */
    int databaseHandle;

    /** ロガー。 */
    Logger logger;

    /**
     * 補正後の時間足テーブルを使用しているか判定する。
     *
     * @return 補正後専用テーブルの場合true。
     */
    bool isCorrectedTable() {
        return this.tableName == "zigzag_elliot_alert_corrected_timeframes";
    }

    /**
     * 時間足別分析INSERT文を生成する。
     *
     * @return パラメーター化したINSERT文。
     */
    string buildInsertSql() {
        string columns = ZigZagElliotAlertTimeFrameMapper::getInsertColumns();

        return SqliteInsertBuilder::build(this.tableName, columns);
    }

    /**
     * 直前に追加したレコードIDを取得する。
     *
     * @param fromInsertId 取得したIDの格納先。
     * @return IDを取得できた場合はtrue。
     */
    bool getLastInsertId(long &fromInsertId) {
        return SqliteExecutor::getLastInsertId(this.databaseHandle, fromInsertId, this.logger, __FUNCTION__,
            this.idRequest, true);
    }

    /**
     * SQLを直接実行する。
     *
     * @param fromSql SQL文字列。
     * @param fromOperationName 操作名。
     * @return 実行に成功した場合はtrue。
     */
    bool executeSql(
        const string fromSql,
        const string fromOperationName
    ) {
        return SqliteExecutor::executeSql(this.databaseHandle, fromSql, fromOperationName, this.logger, __FUNCTION__);
    }

    /**
     * データベースハンドルが利用可能か確認する。
     *
     * @param fromMethodName 呼び出し元メソッド名。
     * @return 利用可能な場合はtrue。
     */
    bool isDatabaseReady(const string fromMethodName) {
        return SqliteConnectionCheck::isDatabaseReady(this.databaseHandle, this.logger, fromMethodName);
    }
};

#endif // MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_TIME_FRAME_DAO_MQH
