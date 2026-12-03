//+------------------------------------------------------------------+
//|                                            H1RangeWarningDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_DAO_MQH
#define MSTNG_H1_RANGE_WARNING_DAO_MQH

#include <Mstng\Common\H1RangeWarning.mqh>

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

        return DatabaseExecute(fromDatabase, sql);
    }

    /**
     * 新規アラートのSnapshotトランザクション内で保存する。旧呼出元は行を追加しない。
     */
    static bool save(const int fromDatabase, const long fromAlertId, const H1RangeWarning &fromValue) {
        if (fromValue.status == "" || fromValue.status == "UNRECORDED") {
            return true;
        }

        string sql = "INSERT INTO zigzag_elliot_alert_h1_range_warnings "
            "(alert_id,version,status,is_warning,enabled,threshold_jpy_pips,entry_direction,h1_wave_direction,"
            "has_pips,h1_pips,has_jpy_pips,h1_jpy_pips) VALUES(?1,1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11)";
        int request = DatabasePrepare(fromDatabase, sql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = fromAlertId > 0 && DatabaseBind(request, 0, fromAlertId)
            && DatabaseBind(request, 1, fromValue.status) && DatabaseBind(request, 2, fromValue.flag())
            && DatabaseBind(request, 3, (int)fromValue.enabled) && DatabaseBind(request, 4, fromValue.threshold)
            && DatabaseBind(request, 5, fromValue.entryDirection) && DatabaseBind(request, 6, fromValue.waveDirection)
            && DatabaseBind(request, 7, (int)fromValue.hasPips) && DatabaseBind(request, 8, fromValue.pips)
            && DatabaseBind(request, 9, (int)fromValue.hasJpyPips) && DatabaseBind(request, 10, fromValue.jpyPips);
        if (success) {
            ResetLastError();
            success = DatabaseRead(request) || GetLastError() == ERR_DATABASE_NO_MORE_DATA;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 保存値だけを読み、同じ親行の換算情報で整合性を確認する。欠損は未記録として返す。
     */
    static bool load(const int fromDatabase, const long fromAlertId, const JpyPipConversion &fromConversion,
            H1RangeWarning &fromValue) {
        fromValue.clear();
        int request = DatabasePrepare(fromDatabase,
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='zigzag_elliot_alert_h1_range_warnings'");
        if (request == INVALID_HANDLE) {
            return false;
        }

        int count = 0;
        bool success = DatabaseRead(request) && DatabaseColumnInteger(request, 0, count);
        DatabaseFinalize(request);
        if (!success || count == 0) {
            return success;
        }

        request = DatabasePrepare(fromDatabase, "SELECT version,status,is_warning,enabled,threshold_jpy_pips,"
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
        success = success && DatabaseColumnInteger(request, 0, version) && version == 1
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
};

#endif
