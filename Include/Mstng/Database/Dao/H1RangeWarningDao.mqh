//+------------------------------------------------------------------+
//|                                            H1RangeWarningDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_DAO_MQH
#define MSTNG_H1_RANGE_WARNING_DAO_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteTableColumns.mqh>
#include <Mstng\Database\Core\SqliteTimedRequest.mqh>

/**
 * アラート保存時のH1値幅注意を独立した付随テーブルへ保存する。
 * 旧アラートは未記録のまま保持し、読取側ではテーブルを作成しない。
 */
class H1RangeWarningDao {
public:
    /**
     * 親アラートと同じ寿命の一対一テーブルを準備する。
     */
    static bool createTable(const int fromDatabase) {
        string sql = "CREATE TABLE IF NOT EXISTS zigzag_elliot_alert_h1_range_warnings ("
            "alert_id INTEGER PRIMARY KEY,version INTEGER NOT NULL,status TEXT NOT NULL,"
            "is_warning INTEGER NOT NULL,enabled INTEGER NOT NULL,threshold_jpy_pips REAL NOT NULL,"
            "entry_direction INTEGER NOT NULL,h1_wave_direction INTEGER NOT NULL,"
            "has_pips INTEGER NOT NULL,h1_pips REAL NOT NULL,has_jpy_pips INTEGER NOT NULL,h1_jpy_pips REAL NOT NULL,"
            "FOREIGN KEY(alert_id) REFERENCES zigzag_elliot_alerts(id) ON DELETE CASCADE)";

        return DatabaseExecute(fromDatabase, sql) && createStatisticsTable(fromDatabase);
    }

    /**
     * 新規アラートのSnapshotトランザクション内で保存する。旧呼出元は行を追加しない。
     */
    static bool save(const int fromDatabase, const long fromAlertId, const H1RangeWarning &fromValue,
            SqliteTimedRequest &fromRequest, SqliteTimedRequest &fromStatisticsRequest) {
        if (fromValue.status == "" || fromValue.status == "UNRECORDED") {
            return true;
        }

        string sql = "INSERT INTO zigzag_elliot_alert_h1_range_warnings "
            "(alert_id,version,status,is_warning,enabled,threshold_jpy_pips,entry_direction,h1_wave_direction,"
            "has_pips,h1_pips,has_jpy_pips,h1_jpy_pips) VALUES(?1,?12,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11)";
        int request = fromRequest.prepare(fromDatabase, sql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        int version = 1;
        double thresholdJpyPips = fromValue.threshold;
        if (fromValue.mode != H1_RANGE_WARNING_FIXED_JPY) {
            version = 2;
            thresholdJpyPips = 0;
        }

        bool success = fromAlertId > 0 && DatabaseBind(request, 0, fromAlertId)
            && DatabaseBind(request, 1, fromValue.status) && DatabaseBind(request, 2, fromValue.flag())
            && DatabaseBind(request, 3, (int)fromValue.enabled) && DatabaseBind(request, 4, thresholdJpyPips)
            && DatabaseBind(request, 5, fromValue.entryDirection) && DatabaseBind(request, 6, fromValue.waveDirection)
            && DatabaseBind(request, 7, (int)fromValue.hasPips) && DatabaseBind(request, 8, fromValue.pips)
            && DatabaseBind(request, 9, (int)fromValue.hasJpyPips) && DatabaseBind(request, 10, fromValue.jpyPips)
            && DatabaseBind(request, 11, version);
        if (success) {
            success = SqliteExecutor::executeDml(request);
        }

        fromRequest.finish(success, "warning.save");
        if (success && version == 2) {
            success = saveStatistics(fromDatabase, fromAlertId, fromValue, fromStatisticsRequest);
        }

        return success;
    }

    /**
     * 単発保存では要求を呼び出し内で解放する。
     */
    static bool save(const int fromDatabase, const long fromAlertId, const H1RangeWarning &fromValue) {
        SqliteTimedRequest request;
        SqliteTimedRequest statisticsRequest;

        return save(fromDatabase, fromAlertId, fromValue, request, statisticsRequest);
    }

    /**
     * 保存値だけを読み、同じ親行の換算情報で整合性を確認する。欠損は未記録として返す。
     */
    static bool load(const int fromDatabase, const long fromAlertId, const JpyPipConversion &fromConversion,
            H1RangeWarning &fromValue) {
        fromValue.clear();
        Logger logger;
        bool exists = false;
        bool success = SqliteTableColumns::hasTable(fromDatabase, "zigzag_elliot_alert_h1_range_warnings",
            exists, logger, __FUNCTION__);
        if (!success || !exists) {
            return success;
        }

        int request = DatabasePrepare(fromDatabase, "SELECT version,status,is_warning,enabled,threshold_jpy_pips,"
            "entry_direction,h1_wave_direction,has_pips,h1_pips,has_jpy_pips,h1_jpy_pips "
            "FROM zigzag_elliot_alert_h1_range_warnings WHERE alert_id=?1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        success = DatabaseBind(request, 0, fromAlertId);
        if (success) {
            ResetLastError();
            if (!DatabaseRead(request)) {
                success = GetLastError() == ERR_DATABASE_NO_MORE_DATA;
                DatabaseFinalize(request);

                return success;
            }
        }

        int version = 0;
        int flag = -1;
        int enabled = 0;
        int hasPips = 0;
        int hasJpyPips = 0;
        string status = "";
        double jpyPips = 0;
        success = success && DatabaseColumnInteger(request, 0, version) && (version == 1 || version == 2)
            && DatabaseColumnText(request, 1, status) && DatabaseColumnInteger(request, 2, flag)
            && DatabaseColumnInteger(request, 3, enabled) && (enabled == 0 || enabled == 1)
            && DatabaseColumnDouble(request, 4, fromValue.threshold)
            && DatabaseColumnInteger(request, 5, fromValue.entryDirection)
            && DatabaseColumnInteger(request, 6, fromValue.waveDirection)
            && DatabaseColumnInteger(request, 7, hasPips) && (hasPips == 0 || hasPips == 1)
            && DatabaseColumnDouble(request, 8, fromValue.pips)
            && DatabaseColumnInteger(request, 9, hasJpyPips) && (hasJpyPips == 0 || hasJpyPips == 1)
            && DatabaseColumnDouble(request, 10, jpyPips);
        DatabaseFinalize(request);
        if (success && version == 2) {
            success = fromValue.threshold == 0 && loadStatistics(fromDatabase, fromAlertId, fromValue);
        }

        fromValue.enabled = enabled == 1;
        fromValue.hasPips = hasPips == 1;
        fromValue.conversion = fromConversion;
        fromValue.evaluate();
        success = success && fromValue.status == status && fromValue.flag() == flag
            && fromValue.hasJpyPips == (hasJpyPips == 1) && MathIsValidNumber(jpyPips)
            && MathAbs(fromValue.jpyPips - jpyPips) < 0.00000001;
        if (!success) {
            fromValue.clear();
        }

        return success;
    }

private:
    /**
     * 統計方式の根拠を分離し、旧JPY列の意味と旧DBの読取互換性を維持する。
     */
    static bool createStatisticsTable(const int fromDatabase) {
        string sql = "CREATE TABLE IF NOT EXISTS zigzag_elliot_alert_h1_range_statistics ("
            "alert_id INTEGER PRIMARY KEY,mode INTEGER NOT NULL,unit TEXT NOT NULL,"
            "parent_wave INTEGER NOT NULL,sample_count INTEGER NOT NULL,period TEXT NOT NULL,"
            "threshold_pips REAL NOT NULL,p50 REAL NOT NULL,p75 REAL NOT NULL,p90 REAL NOT NULL,"
            "FOREIGN KEY(alert_id) REFERENCES zigzag_elliot_alert_h1_range_warnings(alert_id) ON DELETE CASCADE)";

        return DatabaseExecute(fromDatabase, sql);
    }

    /**
     * 同じSnapshotトランザクションで閾値と比較母集団を凍結する。
     */
    static bool saveStatistics(const int fromDatabase, const long fromAlertId, const H1RangeWarning &fromValue,
            SqliteTimedRequest &fromRequest) {
        string sql = "INSERT INTO zigzag_elliot_alert_h1_range_statistics "
            "(alert_id,mode,unit,parent_wave,sample_count,period,threshold_pips,p50,p75,p90) "
            "VALUES(?1,?2,'PIPS',?3,?4,?5,?6,?7,?8,?9)";
        int request = fromRequest.prepare(fromDatabase, sql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromAlertId) && DatabaseBind(request, 1, fromValue.mode)
            && DatabaseBind(request, 2, fromValue.parentWaveIndex) && DatabaseBind(request, 3, fromValue.sampleCount)
            && DatabaseBind(request, 4, fromValue.statisticsPeriod) && DatabaseBind(request, 5, fromValue.threshold)
            && DatabaseBind(request, 6, fromValue.p50) && DatabaseBind(request, 7, fromValue.p75)
            && DatabaseBind(request, 8, fromValue.p90);
        if (success) {
            success = SqliteExecutor::executeDml(request);
        }

        fromRequest.finish(success, "warning.statistics");

        return success;
    }

    /**
     * 記録時の統計を取得する。現在の集計値では補完せず、欠損・単位不一致は失敗とする。
     */
    static bool loadStatistics(const int fromDatabase, const long fromAlertId, H1RangeWarning &fromValue) {
        int request = DatabasePrepare(fromDatabase,
            "SELECT mode,unit,parent_wave,sample_count,period,threshold_pips,p50,p75,p90 "
            "FROM zigzag_elliot_alert_h1_range_statistics WHERE alert_id=?1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        string unit = "";
        bool success = DatabaseBind(request, 0, fromAlertId) && DatabaseRead(request)
            && DatabaseColumnInteger(request, 0, fromValue.mode)
            && fromValue.mode >= H1_RANGE_WARNING_P50 && fromValue.mode <= H1_RANGE_WARNING_P90
            && DatabaseColumnText(request, 1, unit) && unit == "PIPS"
            && DatabaseColumnInteger(request, 2, fromValue.parentWaveIndex)
            && DatabaseColumnInteger(request, 3, fromValue.sampleCount)
            && DatabaseColumnText(request, 4, fromValue.statisticsPeriod)
            && DatabaseColumnDouble(request, 5, fromValue.threshold)
            && DatabaseColumnDouble(request, 6, fromValue.p50)
            && DatabaseColumnDouble(request, 7, fromValue.p75)
            && DatabaseColumnDouble(request, 8, fromValue.p90);
        DatabaseFinalize(request);

        return success;
    }
};

#endif
