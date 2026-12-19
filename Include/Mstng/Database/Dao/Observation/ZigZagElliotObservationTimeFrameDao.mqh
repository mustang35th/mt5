//+------------------------------------------------------------------+
//|                          ZigZagElliotObservationTimeFrameDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_OBSERVATION_TF_DAO_MQH
#define MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_OBSERVATION_TF_DAO_MQH

#include <Mstng\Database\Core\SqliteConnectionCheck.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteInsertBuilder.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationAddedPointMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationJstMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationParentWaveMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationPointDetailsMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationPreviousMotiveSubMigration.mqh>
#include <Mstng\Database\Dao\Migration\Observation\ZigZagElliotObservationPriceMovementMigration.mqh>
#include <Mstng\Database\Entity\Observation\ZigZagElliotObservationTimeFrameEntity.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * ZigZagElliot観測の時間足別分析をSQLiteへ保存するDAO。
 */
class ZigZagElliotObservationTimeFrameDao {
public:
    /**
     * データベースハンドルを指定して初期化する。
     *
     * @param fromDatabaseHandle SQLiteデータベースハンドル。
     */
    ZigZagElliotObservationTimeFrameDao(const int fromDatabaseHandle) {
        this.databaseHandle = fromDatabaseHandle;
        this.savePreviousMotiveSubElliot = false;
        this.savePriceMovement = false;
        this.saveParentWave = false;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 時間足別観測テーブルと検索用インデックスを作成する。
     *
     * @param fromCurrentSchemaOnly 用途検査済みM5としてJST補完を禁止し、M5専用列を準備する場合true。
     * @return 作成に成功した場合true。
     */
    bool createTable(const bool fromCurrentSchemaOnly = false) {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        for (int i = 0; i < ArraySize(this.insertRequests); i++) {
            this.insertRequests[i].close();
        }

        this.idRequest.close();
        string sql = "CREATE TABLE IF NOT EXISTS ";
        sql += "zigzag_elliot_observation_timeframes (";
        sql += "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "observation_id INTEGER NOT NULL,";
        sql += "time_frame INTEGER NOT NULL,";
        sql += "time_frame_text TEXT NOT NULL,";
        sql += "time_frame_order INTEGER NOT NULL CHECK(time_frame_order >= 0),";
        sql += "is_anchor_time_frame INTEGER NOT NULL ";
        sql += "CHECK(is_anchor_time_frame IN (0, 1)),";
        sql += "is_buy INTEGER NOT NULL CHECK(is_buy IN (0, 1)),";
        sql += "buy_sell_label TEXT NOT NULL,";
        sql += "wave_count INTEGER NOT NULL,";
        sql += "latest_wave_index INTEGER NOT NULL,";
        sql += "is_wave_confirmed INTEGER NOT NULL ";
        sql += "CHECK(is_wave_confirmed IN (0, 1)),";
        sql += "is_wave_motive INTEGER NOT NULL ";
        sql += "CHECK(is_wave_motive IN (0, 1)),";
        sql += "is_wave_uptrend INTEGER NOT NULL ";
        sql += "CHECK(is_wave_uptrend IN (0, 1)),";
        sql += "wave_trend_label TEXT NOT NULL,";
        sql += "previous_last_elliot_label TEXT NOT NULL,";
        sql += "point_count INTEGER NOT NULL CHECK(point_count > 0),";
        sql += "latest_elliot_index INTEGER NOT NULL,";
        sql += "latest_elliot_label TEXT NOT NULL,";
        sql += "latest_sub_elliot_index INTEGER NOT NULL,";
        sql += "latest_sub_elliot_label TEXT NOT NULL,";
        sql += "latest_point_time INTEGER NOT NULL CHECK(latest_point_time > 0),";
        sql += "latest_point_time_text TEXT NOT NULL,";
        sql += "latest_point_jst_time INTEGER NOT NULL ";
        sql += "CHECK(latest_point_jst_time > 0),";
        sql += "latest_point_jst_time_text TEXT NOT NULL,";
        sql += "latest_point_rate REAL NOT NULL,";
        sql += "latest_point_is_added INTEGER ";
        sql += "CHECK(latest_point_is_added IS NULL ";
        sql += "OR latest_point_is_added IN (0, 1)),";
        sql += "latest_point_bar_index INTEGER,";
        sql += "latest_point_time_next INTEGER,";
        sql += "latest_point_wave_bars_from_start INTEGER,";
        sql += "latest_point_is_peak INTEGER ";
        sql += "CHECK(latest_point_is_peak IS NULL ";
        sql += "OR latest_point_is_peak IN (0, 1)),";
        sql += "latest_point_pips_diff REAL,";
        sql += "latest_point_fibonacci_percent REAL,";
        sql += "latest_point_fibo_depth_zone INTEGER,";
        sql += "latest_point_fibo_depth_zone_label TEXT,";
        sql += "latest_point_fibonacci_expansion_percent REAL,";
        sql += "latest_point_is_elliot_alphabet INTEGER ";
        sql += "CHECK(latest_point_is_elliot_alphabet IS NULL ";
        sql += "OR latest_point_is_elliot_alphabet IN (0, 1)),";
        sql += "latest_point_org_elliot_index INTEGER,";
        sql += "latest_point_org_elliot_label TEXT,";
        sql += "latest_point_is_correct INTEGER ";
        sql += "CHECK(latest_point_is_correct IS NULL ";
        sql += "OR latest_point_is_correct IN (0, 1)),";
        sql += "previous_open REAL NOT NULL,";
        sql += "previous_high REAL NOT NULL,";
        sql += "previous_low REAL NOT NULL,";
        sql += "previous_close REAL NOT NULL,";
        sql += "current_open REAL NOT NULL,";
        sql += "current_high REAL NOT NULL,";
        sql += "current_low REAL NOT NULL,";
        sql += "current_close REAL NOT NULL,";
        sql += "is_fibo_expansion_available INTEGER NOT NULL ";
        sql += "CHECK(is_fibo_expansion_available IN (0, 1)),";
        sql += "fe618_price REAL NOT NULL,";
        sql += "fe1000_price REAL NOT NULL,";
        sql += "fe1272_price REAL NOT NULL,";
        sql += "fe1618_price REAL NOT NULL,";
        sql += "fe2000_price REAL NOT NULL,";
        sql += "distance_to_fe2000_pips REAL NOT NULL,";
        sql += "oscillator_count INTEGER NOT NULL,";
        sql += "is_oscillator_buy INTEGER NOT NULL ";
        sql += "CHECK(is_oscillator_buy IN (0, 1)),";
        sql += "stochastic_main_order INTEGER NOT NULL,";
        sql += "stochastic_main_order_text TEXT NOT NULL,";
        sql += "stochastic_main_direction_text TEXT NOT NULL,";
        sql += "stochastic_short_count INTEGER NOT NULL,";
        sql += "stochastic_short_main REAL NOT NULL,";
        sql += "stochastic_short_signal REAL NOT NULL,";
        sql += "stochastic_middle_count INTEGER NOT NULL,";
        sql += "stochastic_middle_main REAL NOT NULL,";
        sql += "stochastic_middle_signal REAL NOT NULL,";
        sql += "stochastic_long_count INTEGER NOT NULL,";
        sql += "stochastic_long_main REAL NOT NULL,";
        sql += "stochastic_long_signal REAL NOT NULL,";
        sql += "gmma_trend_count INTEGER NOT NULL,";
        sql += "gmma_cross_count INTEGER NOT NULL,";
        sql += "ema30 REAL NOT NULL,";
        sql += "ema60 REAL NOT NULL,";
        sql += "ema30_ema60_diff_pips REAL NOT NULL,";
        sql += "atr14_pips REAL NOT NULL,";
        sql += "ema200_close1 REAL NOT NULL,";
        sql += "ema200_shift1 REAL NOT NULL,";
        sql += "ema200_compare REAL NOT NULL,";
        sql += "ema200_slope_pips REAL NOT NULL,";
        sql += "ema200_close_diff_pips REAL NOT NULL,";
        sql += "ema200_close_position INTEGER NOT NULL,";
        sql += "ema200_slope_direction INTEGER NOT NULL,";
        sql += "ema200_up_count INTEGER NOT NULL,";
        sql += "ema200_down_count INTEGER NOT NULL,";
        sql += "ema200_trend_count INTEGER NOT NULL,";
        sql += "is_ema200_buy INTEGER NOT NULL CHECK(is_ema200_buy IN (0, 1)),";
        sql += "is_ema200_sell INTEGER NOT NULL CHECK(is_ema200_sell IN (0, 1)),";
        sql += "created_at INTEGER NOT NULL,";
        sql += "created_at_text TEXT NOT NULL,";
        sql += "FOREIGN KEY(observation_id) REFERENCES ";
        sql += "zigzag_elliot_observations(id) ON DELETE CASCADE,";
        sql += "UNIQUE(observation_id, time_frame),";
        sql += "UNIQUE(observation_id, time_frame_order)";
        sql += ")";

        if (!this.executeSql(
                sql,
                "zigzag_elliot_observation_timeframes table"
            )) {
            return false;
        }

        if (!ZigZagElliotObservationJstMigration::execute(
                this.databaseHandle,
                "zigzag_elliot_observation_timeframes",
                "latest_point_time",
                "latest_point_jst_time",
                "latest_point_jst_time_text",
                fromCurrentSchemaOnly
            )) {
            return false;
        }

        if (!ZigZagElliotObservationAddedPointMigration::execute(
                this.databaseHandle
            )) {
            return false;
        }

        if (!ZigZagElliotObservationPointDetailsMigration::execute(
                this.databaseHandle
            )) {
            return false;
        }

        if (fromCurrentSchemaOnly
                && !ZigZagElliotObservationPreviousMotiveSubMigration::execute(this.databaseHandle)) {
            return false;
        }

        if (fromCurrentSchemaOnly
                && !ZigZagElliotObservationPriceMovementMigration::execute(this.databaseHandle)) {
            return false;
        }

        if (fromCurrentSchemaOnly
                && !ZigZagElliotObservationParentWaveMigration::execute(this.databaseHandle)) {
            return false;
        }

        this.saveParentWave = fromCurrentSchemaOnly;
        this.savePreviousMotiveSubElliot = fromCurrentSchemaOnly;
        this.savePriceMovement = fromCurrentSchemaOnly;

        sql = "CREATE UNIQUE INDEX IF NOT EXISTS ";
        sql += "idx_zigzag_elliot_observation_timeframes_anchor ";
        sql += "ON zigzag_elliot_observation_timeframes(observation_id) ";
        sql += "WHERE is_anchor_time_frame = 1";

        if (!this.executeSql(sql, "zigzag elliot observation anchor index")) {
            return false;
        }

        sql = "CREATE INDEX IF NOT EXISTS ";
        sql += "idx_zigzag_elliot_observation_timeframes_wave_lookup ";
        sql += "ON zigzag_elliot_observation_timeframes(";
        sql += "time_frame, latest_elliot_label, is_wave_motive,";
        sql += " is_wave_uptrend)";

        if (!this.executeSql(sql, "zigzag elliot observation wave index")) {
            return false;
        }

        this.logger.info(
            __FUNCTION__,
            "zigzag_elliot_observation_timeframes table and indexes are ready."
        );

        return true;
    }

    /**
     * 時間足別観測を保存する。
     *
     * 保存成功時はIDをfromEntity.idへ設定する。
     *
     * @param fromEntity 保存対象エンティティ。
     * @return 保存に成功した場合true。
     */
    bool insert(ZigZagElliotObservationTimeFrameEntity &fromEntity) {
        if (!this.isDatabaseReady(__FUNCTION__)) {
            return false;
        }

        fromEntity.id = 0;

        int slot = this.getInsertSlot(fromEntity);
        int requestHandle = this.insertRequests[slot].getHandle();
        if (requestHandle == INVALID_HANDLE) {
            ResetLastError();
            requestHandle = this.insertRequests[slot].prepare(this.databaseHandle, this.buildInsertSql());
        }

        if (requestHandle == INVALID_HANDLE) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("DatabasePrepare failed. error=%d", GetLastError())
            );

            return false;
        }

        if (!this.bindEntity(requestHandle, fromEntity)) {
            int bindErrorCode = GetLastError();
            this.insertRequests[slot].close();
            this.logger.error(
                __FUNCTION__,
                StringFormat("DatabaseBind failed. error=%d", bindErrorCode)
            );

            return false;
        }

        bool isExecuted = SqliteExecutor::executeRequest(
            this.logger, requestHandle,
            __FUNCTION__,
            "insert observation timeframe"
        );
        this.insertRequests[slot].finish(isExecuted && this.saveParentWave);

        if (!isExecuted) {
            return false;
        }

        return this.getLastInsertId(fromEntity.id);
    }

private:
    /** 親波なし1種と、親波ありで比率種別・比率値の有無を分けた4種。 */
    SqliteReusableRequest insertRequests[5];

    /** 各時間足のINSERT直後に読み取る採番用SQL。 */
    SqliteReusableRequest idRequest;

    /** データベースハンドル。 */
    int databaseHandle;

    /** M5専用の直前推進波副次波列を保存する場合true。 */
    bool savePreviousMotiveSubElliot;

    /** M5専用の値動き列を保存する場合true。 */
    bool savePriceMovement;

    /** M5専用の親波区間を保存する場合true。 */
    bool saveParentWave;

    /** ロガー。 */
    Logger logger;

    /**
     * 未バインドの親波列を常にSQL NULLに保つため、同じ列の組み合わせだけを再利用する。
     */
    int getInsertSlot(const ZigZagElliotObservationTimeFrameEntity &fromEntity) {
        if (!this.saveParentWave || fromEntity.parentInfoStatus != "AVAILABLE") {
            return 0;
        }

        int slot = 1;
        if (fromEntity.parentRatioType != "") {
            slot++;
        }
        if (fromEntity.parentRatioStatus == "AVAILABLE") {
            slot += 2;
        }

        return slot;
    }

    /**
     * 時間足別観測INSERT文を生成する。
     *
     * @return パラメーター化したINSERT文。
     */
    string buildInsertSql() {
        string columns = "observation_id, time_frame, time_frame_text, time_frame_order,";
        columns += " is_anchor_time_frame, is_buy, buy_sell_label, wave_count,";
        columns += " latest_wave_index, is_wave_confirmed, is_wave_motive,";
        columns += " is_wave_uptrend, wave_trend_label, previous_last_elliot_label,";
        columns += " point_count, latest_elliot_index, latest_elliot_label,";
        columns += " latest_sub_elliot_index, latest_sub_elliot_label,";
        columns += " latest_point_time, latest_point_time_text,";
        columns += " latest_point_jst_time, latest_point_jst_time_text,";
        columns += " latest_point_rate, latest_point_is_added,";
        columns += " latest_point_bar_index, latest_point_time_next,";
        columns += " latest_point_wave_bars_from_start, latest_point_is_peak,";
        columns += " latest_point_pips_diff, latest_point_fibonacci_percent,";
        columns += " latest_point_fibo_depth_zone,";
        columns += " latest_point_fibo_depth_zone_label,";
        columns += " latest_point_fibonacci_expansion_percent,";
        columns += " latest_point_is_elliot_alphabet,";
        columns += " latest_point_org_elliot_index,";
        columns += " latest_point_org_elliot_label, latest_point_is_correct,";
        columns += " previous_open, previous_high, previous_low, previous_close,";
        columns += " current_open, current_high, current_low, current_close,";
        columns += " is_fibo_expansion_available, fe618_price, fe1000_price,";
        columns += " fe1272_price, fe1618_price, fe2000_price,";
        columns += " distance_to_fe2000_pips, oscillator_count, is_oscillator_buy,";
        columns += " stochastic_main_order, stochastic_main_order_text,";
        columns += " stochastic_main_direction_text, stochastic_short_count,";
        columns += " stochastic_short_main, stochastic_short_signal,";
        columns += " stochastic_middle_count, stochastic_middle_main,";
        columns += " stochastic_middle_signal, stochastic_long_count,";
        columns += " stochastic_long_main, stochastic_long_signal,";
        columns += " gmma_trend_count, gmma_cross_count, ema30, ema60,";
        columns += " ema30_ema60_diff_pips, atr14_pips, ema200_close1,";
        columns += " ema200_shift1, ema200_compare, ema200_slope_pips,";
        columns += " ema200_close_diff_pips, ema200_close_position,";
        columns += " ema200_slope_direction, ema200_up_count, ema200_down_count,";
        columns += " ema200_trend_count, is_ema200_buy, is_ema200_sell,";
        columns += " created_at, created_at_text";
        if (this.savePreviousMotiveSubElliot) {
            columns += ", previous_motive_sub_elliot_index";
        }
        if (this.savePriceMovement) {
            columns += ", is_price_movement_valid, price_movement_level";
            columns += ", price_movement_average_range_pips, price_movement_reference_atr_pips";
            columns += ", price_movement_activity_ratio, is_price_movement_spread_valid";
            columns += ", price_movement_range_spread_ratio, price_movement_reference_bar_time";
        }

        if (this.saveParentWave) {
            columns += ", parent_info_status";
            columns += ", parent_wave_index";
            columns += ", parent_wave_label";
            columns += ", parent_is_uptrend";
            columns += ", parent_pips_diff";
            columns += ", parent_ratio_status";
            columns += ", parent_ratio_type";
            columns += ", parent_ratio";
            columns += ", parent_start_time";
            columns += ", parent_end_time";
            columns += ", parent_start_rate";
            columns += ", parent_end_rate";
        }

        return SqliteInsertBuilder::build("zigzag_elliot_observation_timeframes", columns);
    }

    /**
     * 時間足別観測INSERTパラメーターを設定する。
     *
     * @param fromRequestHandle リクエストハンドル。
     * @param fromEntity 保存対象エンティティ。
     * @return 全パラメーターを設定できた場合true。
     */
    bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotObservationTimeFrameEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = DatabaseBind(
            fromRequestHandle,
            index++,
            fromEntity.observationId
        );

        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrame);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameText);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameOrder);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.isAnchorTimeFrame
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isBuy);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.buySellLabel);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.waveCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.latestWaveIndex);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.isWaveConfirmed
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveMotive);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveUptrend);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.waveTrendLabel);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.previousLastElliotLabel
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.pointCount);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestElliotIndex
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestElliotLabel
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestSubElliotIndex
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestSubElliotLabel
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointTime
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointTimeText
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointJstTime
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointJstTimeText
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointRate
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointIsAdded
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointBarIndex
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointTimeNext
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointWaveBarsFromStart
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointIsPeak
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointPipsDiff
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointFibonacciPercent
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointFiboDepthZone
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointFiboDepthZoneLabel
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointFibonacciExpansionPercent
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointIsElliotAlphabet
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointOrgElliotIndex
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointOrgElliotLabel
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.latestPointIsCorrect
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.previousOpen);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.previousHigh);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.previousLow);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.previousClose);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currentOpen);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currentHigh);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currentLow);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.currentClose);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.isFiboExpansionAvailable
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe618Price);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe1000Price);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe1272Price);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe1618Price);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.fe2000Price);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.distanceToFe2000Pips
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.oscillatorCount);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.isOscillatorBuy
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMainOrder
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMainOrderText
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMainDirectionText
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticShortCount
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticShortMain
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticShortSignal
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMiddleCount
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMiddleMain
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticMiddleSignal
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticLongCount
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticLongMain
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.stochasticLongSignal
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaTrendCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaCrossCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema30);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema60);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.ema30Ema60DiffPips
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.atr14Pips);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Close1);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Shift1);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Compare);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200SlopePips);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.ema200CloseDiffPips
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.ema200ClosePosition
            );
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.ema200SlopeDirection
            );
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200UpCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200DownCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.ema200TrendCount);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Buy);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Sell);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt);
        }
        if (isBound) {
            isBound = DatabaseBind(
                fromRequestHandle,
                index++,
                fromEntity.createdAtText
            );
        }

        if (isBound && this.savePreviousMotiveSubElliot) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.previousMotiveSubElliotIndex);
        }

        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementValid);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementLevel);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementAverageRangePips);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceAtrPips);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementActivityRatio);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementSpreadValid);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementRangeSpreadRatio);
        }
        if (isBound && this.savePriceMovement) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceBarTime);
        }

        if (isBound && this.saveParentWave) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentInfoStatus);
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveIndex);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveLabel);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentIsUptrend);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentPipsDiff);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioStatus);
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE" && fromEntity.parentRatioType != "") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioType);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE" && fromEntity.parentRatioStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatio);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartTime);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndTime);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartRate);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        if (isBound && this.saveParentWave) {
            if (fromEntity.parentInfoStatus == "AVAILABLE") {
                isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndRate);
            } else {
                // この組み合わせでは常に未バインド（SQL NULL）。
                index++;
            }
        }

        return isBound && index == this.getInsertParameterCount();
    }

    /**
     * 保存用途に対応するINSERTパラメーター数を返す。
     *
     * @return H1は87、M5は108。
     */
    int getInsertParameterCount() {
        int count = 87;
        if (this.savePreviousMotiveSubElliot) {
            count++;
        }
        if (this.savePriceMovement) {
            count += 8;
        }

        if (this.saveParentWave) {
            count += 12;
        }

        return count;
    }

    /**
     * 直前に追加したレコードIDを取得する。
     *
     * @param fromInsertId 取得したIDの格納先。
     * @return IDを取得できた場合true。
     */
    bool getLastInsertId(long &fromInsertId) {
        return SqliteExecutor::getLastInsertId(this.databaseHandle, fromInsertId, this.logger, __FUNCTION__,
            this.idRequest, this.saveParentWave);
    }

    /**
     * SQLを直接実行する。
     *
     * @param fromSql SQL文字列。
     * @param fromOperationName 操作名。
     * @return 実行に成功した場合true。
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
     * @return 利用可能な場合true。
     */
    bool isDatabaseReady(const string fromMethodName) {
        return SqliteConnectionCheck::isDatabaseReady(this.databaseHandle, this.logger, fromMethodName);
    }
};

#endif // MSTNG_DATABASE_DAO_ZIGZAG_ELLIOT_OBSERVATION_TF_DAO_MQH
