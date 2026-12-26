//+------------------------------------------------------------------+
//|                                      M5ObservationSqlBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SQL_BUILDER_MQH
#define MSTNG_M5_OBSERVATION_SQL_BUILDER_MQH

#include <Mstng\Database\Query\M5ObservationHourlySql.mqh>
#include <Mstng\Database\Query\M5ObservationProjection.mqh>
#include <Mstng\Database\Query\M5ObservationSymbolSql.mqh>

/**
 * 保存M5観測の列と索引の有無に合わせて読込SQLを生成する。
 * DB接続や生成済みSQLの管理は読込側で行う。
 */
class M5ObservationSqlBuilder {
public:
    /**
     * 指定列がすべて存在することを確認する。
     */
    static bool hasColumns(const string fromColumns, const string fromRequired) {
        string names[];
        int count = StringSplit(fromRequired, ',', names);
        for (int i = 0; i < count; i++) {
            if (StringFind(fromColumns, "," + names[i] + ",") < 0) {
                return false;
            }
        }

        return true;
    }

    /**
     * 表示範囲とは独立した互換Runの選択SQLを生成する。
     * 候補Runごとの存在確認では、同一銘柄の全期間を繰り返し走査しないようにする。
     */
    static string buildRunSql(const string fromMetricsColumns, const bool fromUseRunIndex) {
        string capture = M5ObservationSqlBuilder::captureExpression(fromMetricsColumns);
        string sql = "SELECT r.id,r.analysis_version,r.analysis_input_hash FROM zigzag_elliot_alert_runs r ";
        sql += "WHERE r.source_mode=?2 AND r.source_server=?3 AND (?4=0 OR r.id=?4) ";
        sql += "AND r.schema_version=1 AND r.strategy='M5_OBSERVATION_ALL' ";
        sql += "AND r.strategy_version='M5_OBSERVATION_ALL_V1' ";
        sql += "AND substr(r.analysis_input_text,1,26)='M5_OBSERVATION_PROFILE_V1|' ";
        sql += "AND r.analysis_version<>'' AND r.analysis_input_hash<>'' ";
        sql += "AND EXISTS (SELECT 1 FROM zigzag_elliot_observations o ";
        if (fromUseRunIndex) {
            sql += "INDEXED BY idx_zigzag_elliot_observations_run_id ";
        }

        sql += "WHERE o.run_id=r.id ";
        sql += "AND o.symbol_name=?1 AND o.source_mode=r.source_mode AND o.source_server=r.source_server ";
        sql += "AND o.anchor_time_frame=5 AND o.anchor_bar_time>0 AND o.anchor_bar_time<=?5 ";
        sql += "AND (" + capture + " IS NULL OR " + capture + "<=?5)) ";
        sql += "ORDER BY r.id DESC LIMIT 1";

        return sql;
    }

    /**
     * 同じ設定の対象Run以前からM5時刻ごとに最新Runを選び、保存7足を一括取得する。
     * 同じRun・時刻の重複は残して検査し、2001件目で表示上限超過を検出する。
     */
    static string buildRecordsSql(const string fromRunColumns, const string fromObservationColumns,
            const string fromFrameColumns, const string fromMetricsColumns, const bool fromMarkersOnly,
            const bool fromHourly = false, const bool fromUseSymbolBarIndex = false) {
        string rows = M5ObservationSqlBuilder::buildRecordRows(fromRunColumns, fromObservationColumns,
            fromFrameColumns, fromMetricsColumns, fromMarkersOnly, fromHourly, fromUseSymbolBarIndex);

        return M5ObservationSqlBuilder::orderRecords(rows);
    }

    /**
     * H1の通常読込と銘柄照合が共有する、出力順を確定する前の取得SQLを生成する。
     * 時刻ごとのRun選択と件数制限に必要な並び順は維持する。
     */
    static string buildRecordRows(const string fromRunColumns, const string fromObservationColumns,
            const string fromFrameColumns, const string fromMetricsColumns, const bool fromMarkersOnly,
            const bool fromHourly, const bool fromUseSymbolBarIndex = false, const int fromNavigationSeconds = 0) {
        string capture = M5ObservationSqlBuilder::captureExpression(fromMetricsColumns);
        string sql = "WITH compatible_runs AS (SELECT r.id," + M5ObservationProjection::optionalColumn(fromRunColumns, "run_uid", "r.")
            + " AS original_run_uid FROM zigzag_elliot_alert_runs r ";
        sql += "JOIN zigzag_elliot_alert_runs target ON target.id=?1 ";
        sql += "WHERE r.id<=target.id AND r.source_mode=?3 AND r.source_server=?4 ";
        sql += "AND r.schema_version=target.schema_version AND r.strategy=target.strategy ";
        sql += "AND r.strategy_version=target.strategy_version AND r.analysis_version=target.analysis_version ";
        sql += "AND r.analysis_input_hash=target.analysis_input_hash ";
        sql += "AND r.analysis_input_text=target.analysis_input_text), ";

        // 時刻ごとの最大Runを候補行に付け、同一Runの重複は検査用に残す。
        sql += "candidates AS (SELECT o.id,o.run_id,o.anchor_bar_time,r.original_run_uid,";
        sql += "MAX(o.run_id) OVER (PARTITION BY o.anchor_bar_time) AS preferred_run_id,";
        sql += capture + " AS recorded_capture_time,";
        sql += M5ObservationSqlBuilder::metricsCountExpression(fromMetricsColumns) + " AS recorded_metric_count ";
        if (fromUseSymbolBarIndex) {
            sql += M5ObservationSqlBuilder::indexedMarkerSource();
        } else {
            sql += "FROM zigzag_elliot_observations o ";
        }

        sql += "JOIN compatible_runs r ON r.id=o.run_id ";
        sql += "WHERE o.symbol_name=?2 AND o.source_mode=?3 AND o.source_server=?4 ";
        sql += "AND o.anchor_bar_time>=?5 AND o.anchor_bar_time<?6 AND o.anchor_bar_time<=?7 ";
        // 移動候補は足の開始時刻だけを残す。M1もその足を含むM5枠を使う。
        bool navigation = fromMarkersOnly && fromNavigationSeconds > 0;
        if (navigation && fromNavigationSeconds > 300) {
            sql += "AND o.anchor_bar_time%" + IntegerToString(fromNavigationSeconds) + "=0 ";
        }

        // 既知時刻は正の値。取得時刻が未記録の行も従来どおり候補に含める。
        sql += "AND COALESCE(" + capture + ",0)<=?7), ";
        sql += "selected AS (SELECT * FROM candidates WHERE run_id=preferred_run_id ";
        sql += "ORDER BY anchor_bar_time,id LIMIT 2001) ";

        // 件数を制限してから親観測の詳細と時間足を取得する。
        bool hourly = fromMarkersOnly && fromHourly && !navigation;
        if (hourly) {
            sql += M5ObservationHourlySql::ranked();
        }

        sql += M5ObservationProjection::selectColumns(fromObservationColumns, fromFrameColumns, fromMarkersOnly, navigation);
        if (hourly) {
            sql += M5ObservationHourlySql::joinFrames();
        } else {
            sql += " FROM selected s JOIN zigzag_elliot_observations o ON o.id=s.id ";
            if (!navigation) {
                sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=o.id ";
            }
        }

        return sql;
    }

    /**
     * 通常読込では親観測順に返す。銘柄照合は外側のSQLで順序を決めるため適用しない。
     */
    static string orderRecords(const string fromRows) {
        return fromRows + "ORDER BY s.anchor_bar_time,s.id";
    }

    /**
     * マーカーの全列を同じ順序で直列化する。欠損値と空文字、価格の微差を区別する。
     * JSON関数のない環境では通常読込に戻す。
     */
    static string buildSymbolSql(const string fromMarkerSql) {
        return M5ObservationSymbolSql::buildSymbolSql(fromMarkerSql);
    }

    /**
     * ID増分から追加された最古の表示時刻を探す。子行の修正・削除は定期全体照合で検出する。
     */
    static string buildInsertedRangeSql() {
        string sql = "SELECT (SELECT COALESCE(MAX(id),0) FROM zigzag_elliot_observations),";
        sql += "COALESCE(MIN(anchor_bar_time),0) FROM zigzag_elliot_observations NOT INDEXED ";
        sql += "WHERE id>?1 AND symbol_name=?2 AND source_mode=?3 AND source_server=?4 ";
        sql += "AND anchor_bar_time>=?5 AND anchor_bar_time<?6 AND anchor_bar_time<=?7";

        return sql;
    }

private:
    /**
     * 基準足を先に決めて銘柄別索引の時刻範囲を直接検索する。
     * 5だけに絞ると不正な基準足や同時刻の重複が検査から漏れるため、両側の値とNULLも残す。
     */
    static string indexedMarkerSource() {
        string indexName = "idx_zigzag_elliot_observations_mode_symbol_bar";
        string otherFrames = "SELECT DISTINCT anchor_time_frame FROM zigzag_elliot_observations INDEXED BY "
            + indexName + " WHERE source_mode=?3 AND symbol_name=?2 AND anchor_time_frame";

        return "FROM (SELECT 5 AS tf UNION ALL SELECT NULL UNION ALL " + otherFrames + "<5 UNION ALL "
            + otherFrames + ">5) frames CROSS JOIN zigzag_elliot_observations o INDEXED BY "
            + indexName + " ON o.anchor_time_frame IS frames.tf ";
    }


    /**
     * 品質表の観測ID索引で保存取得時刻を取得する。全表集計は行わない。
     */
    static string captureExpression(const string fromMetricsColumns) {
        if (!M5ObservationSqlBuilder::hasColumns(fromMetricsColumns, "observation_id,capture_market_time")) {
            return "NULL";
        }

        return "(SELECT MAX(capture_market_time) FROM zigzag_elliot_observation_capture_metrics "
            + "WHERE observation_id=o.id)";
    }

    /**
     * 同じ観測IDの品質行数を索引で取得し、破損DBの重複を検査できるようにする。
     */
    static string metricsCountExpression(const string fromMetricsColumns) {
        if (fromMetricsColumns == ",") {
            return "NULL";
        }

        return "(SELECT COUNT(*) FROM zigzag_elliot_observation_capture_metrics WHERE observation_id=o.id)";
    }
};

#endif
