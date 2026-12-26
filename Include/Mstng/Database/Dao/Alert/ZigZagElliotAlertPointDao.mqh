//+------------------------------------------------------------------+
//|                                    ZigZagElliotAlertPointDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_POINT_DAO_MQH
#define MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_POINT_DAO_MQH

#include <Mstng\Database\Core\SqliteConnectionCheck.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteInsertBuilder.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertPointEntity.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertPointMapper.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * ZigZagElliotアラートのWave構成ポイントをSQLiteへ保存するDAO。
 */
class ZigZagElliotAlertPointDao {
public:
    /**
     * 使用するデータベースハンドルを指定して初期化する。
     *
     * @param fromDatabaseHandle データベースハンドル。
     * @param fromCorrectedAnalysis 補正後専用テーブルを使用する場合true。
     */
    ZigZagElliotAlertPointDao(
        const int fromDatabaseHandle,
        const bool fromCorrectedAnalysis = false
    ) {
        this.tableName = "zigzag_elliot_alert_points";
        this.parentTableName = "zigzag_elliot_alert_timeframes";
        if (fromCorrectedAnalysis) {
            this.tableName = "zigzag_elliot_alert_corrected_points";
            this.parentTableName = "zigzag_elliot_alert_corrected_timeframes";
        }
        this.databaseHandle = fromDatabaseHandle;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * Wave構成ポイントテーブルとインデックスを作成する。
     *
     * @return 作成または存在確認に成功した場合はtrue。
     */
    bool createTable() {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        string sql = "CREATE TABLE IF NOT EXISTS " + this.tableName + " (";
        sql += "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "alert_timeframe_id INTEGER NOT NULL,";
        sql += "point_order INTEGER NOT NULL,";
        sql += "is_latest INTEGER NOT NULL CHECK(is_latest IN (0, 1)),";
        sql += "is_signal_reference INTEGER NOT NULL ";
        sql += "CHECK(is_signal_reference IN (0, 1)),";
        sql += "rate REAL NOT NULL,";
        sql += "bar_index INTEGER NOT NULL,";
        sql += "bar_time INTEGER NOT NULL,";
        sql += "bar_time_text TEXT NOT NULL,";
        sql += "is_bar_time_next_available INTEGER NOT NULL ";
        sql += "CHECK(is_bar_time_next_available IN (0, 1)),";
        sql += "bar_time_next INTEGER NOT NULL,";
        sql += "bar_time_next_text TEXT NOT NULL,";
        sql += "wave_bars_from_start INTEGER NOT NULL,";
        sql += "is_peak INTEGER NOT NULL CHECK(is_peak IN (0, 1)),";
        sql += "is_added_point INTEGER NOT NULL CHECK(is_added_point IN (0, 1)),";
        sql += "pips_diff REAL NOT NULL,";
        sql += "is_fibonacci_available INTEGER NOT NULL ";
        sql += "CHECK(is_fibonacci_available IN (0, 1)),";
        sql += "fibonacci_percent REAL NOT NULL,";
        sql += "fibo_depth_zone INTEGER NOT NULL,";
        sql += "fibo_depth_zone_label TEXT NOT NULL,";
        sql += "is_fibonacci_expansion_available INTEGER NOT NULL ";
        sql += "CHECK(is_fibonacci_expansion_available IN (0, 1)),";
        sql += "fibonacci_expansion_percent REAL NOT NULL,";
        sql += "is_elliot_alphabet INTEGER NOT NULL ";
        sql += "CHECK(is_elliot_alphabet IN (0, 1)),";
        sql += "elliot_index INTEGER NOT NULL,";
        sql += "elliot_label TEXT NOT NULL,";
        sql += "is_sub_elliot_available INTEGER NOT NULL ";
        sql += "CHECK(is_sub_elliot_available IN (0, 1)),";
        sql += "sub_elliot_index INTEGER NOT NULL,";
        sql += "sub_elliot_label TEXT NOT NULL,";
        sql += "is_original_elliot_available INTEGER NOT NULL ";
        sql += "CHECK(is_original_elliot_available IN (0, 1)),";
        sql += "org_elliot_index INTEGER NOT NULL,";
        sql += "org_elliot_label TEXT NOT NULL,";
        sql += "is_correct INTEGER NOT NULL CHECK(is_correct IN (0, 1)),";
        sql += "created_at INTEGER NOT NULL,";
        sql += "created_at_text TEXT NOT NULL,";
        sql += "FOREIGN KEY(alert_timeframe_id) REFERENCES ";
        sql += this.parentTableName + "(id) ON DELETE CASCADE,";
        sql += "UNIQUE(alert_timeframe_id, point_order)";
        sql += ")";

        if (!this.executeSql(sql, this.tableName + " table")) {
            return false;
        }

        sql = "CREATE UNIQUE INDEX IF NOT EXISTS ";
        sql += "idx_" + this.tableName + "_latest ";
        sql += "ON " + this.tableName + "(alert_timeframe_id) ";
        sql += "WHERE is_latest = 1";

        if (!this.executeSql(sql, "zigzag elliot latest point index")) {
            return false;
        }

        sql = "CREATE UNIQUE INDEX IF NOT EXISTS ";
        sql += "idx_" + this.tableName + "_signal_reference ";
        sql += "ON " + this.tableName + "(alert_timeframe_id) ";
        sql += "WHERE is_signal_reference = 1";

        if (!this.executeSql(sql, "zigzag elliot signal reference index")) {
            return false;
        }

        sql = "CREATE INDEX IF NOT EXISTS ";
        sql += "idx_" + this.tableName + "_wave_lookup ";
        sql += "ON " + this.tableName + "(";
        sql += "elliot_label, sub_elliot_label, bar_time)";

        if (!this.executeSql(sql, "zigzag elliot point wave index")) {
            return false;
        }

        this.logger.info(
            __FUNCTION__,
            this.tableName + " table and indexes are ready."
        );

        return true;
    }

    /**
     * Wave構成ポイントを保存する。
     *
     * timeFrameは親ID割り当て用の論理項目であり保存しない。
     * 保存成功時はポイントIDをfromEntity.idへ設定する。
     *
     * @param fromEntity 保存対象エンティティ。
     * @return 保存に成功した場合はtrue。
     */
    bool insert(ZigZagElliotAlertPointEntity &fromEntity) {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        fromEntity.id = 0;

        // 通常・補正のテーブルはDAOごとに固定。Mapperで毎回全33列を設定する。
        int requestHandle = this.insertRequest.getHandle();
        ResetLastError();
        if (requestHandle == INVALID_HANDLE) {
            requestHandle = this.insertRequest.prepare(this.databaseHandle, this.buildInsertSql());
        }

        if (requestHandle == INVALID_HANDLE) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        if (!ZigZagElliotAlertPointMapper::bindEntity(requestHandle, fromEntity)) {
            int bindErrorCode = GetLastError();
            this.insertRequest.close();
            this.logger.error(
                __FUNCTION__,
                StringFormat("DatabaseBind failed. error=%d", bindErrorCode)
            );

            return false;
        }

        bool isExecuted = SqliteExecutor::executeRequest(
            this.logger, requestHandle,
            __FUNCTION__,
            "insert alert point"
        );
        this.insertRequest.finish(isExecuted);
        if (!isExecuted) {
            return false;
        }

        return this.getLastInsertId(fromEntity.id);
    }

private:
    /** この接続・テーブルだけで使うINSERT。DAOの解放時に破棄する。 */
    SqliteReusableRequest insertRequest;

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
     * Wave構成ポイントINSERT文を生成する。
     *
     * @return パラメーター化したINSERT文。
     */
    string buildInsertSql() {
        string columns = ZigZagElliotAlertPointMapper::getInsertColumns();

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

#endif // MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_ALERT_POINT_DAO_MQH
