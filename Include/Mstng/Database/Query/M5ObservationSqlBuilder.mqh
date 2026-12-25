//+------------------------------------------------------------------+
//|                                      M5ObservationSqlBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SQL_BUILDER_MQH
#define MSTNG_M5_OBSERVATION_SQL_BUILDER_MQH

#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>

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
            const bool fromHourly = false) {
        string capture = M5ObservationSqlBuilder::captureExpression(fromMetricsColumns);
        string sql = "WITH compatible_runs AS (SELECT r.id," + M5ObservationSqlBuilder::optionalColumn(fromRunColumns, "run_uid", "r.")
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
        sql += "FROM zigzag_elliot_observations o JOIN compatible_runs r ON r.id=o.run_id ";
        sql += "WHERE o.symbol_name=?2 AND o.source_mode=?3 AND o.source_server=?4 ";
        sql += "AND o.anchor_bar_time>=?5 AND o.anchor_bar_time<?6 AND o.anchor_bar_time<=?7 ";
        // 既知時刻は正の値。取得時刻が未記録の行も従来どおり候補に含める。
        sql += "AND COALESCE(" + capture + ",0)<=?7), ";
        sql += "selected AS (SELECT * FROM candidates WHERE run_id=preferred_run_id ";
        sql += "ORDER BY anchor_bar_time,id LIMIT 2001) ";

        // 件数を制限してから親観測の詳細と時間足を取得する。
        bool hourly = fromMarkersOnly && fromHourly;
        if (hourly) {
            // M5の件数と補正照合用の親行を維持し、代表選択はH1ObservationRepresentativeCacheと揃える。
            sql += ", ranked AS (SELECT selected.*,ROW_NUMBER() OVER (PARTITION BY anchor_bar_time/3600 ";
            sql += "ORDER BY CASE WHEN recorded_capture_time>0 THEN recorded_capture_time ELSE anchor_bar_time END DESC,";
            sql += "id DESC) AS hourly_rank,MAX(anchor_bar_time%300) OVER (PARTITION BY anchor_bar_time/3600) AS offset_sec ";
            sql += "FROM selected) ";
        }

        sql += "SELECT o.id,o.run_id,o.anchor_bar_time,";
        sql += M5ObservationSqlBuilder::optionalColumn(fromObservationColumns, "anchor_jst_time", "o.");
        sql += ",s.recorded_capture_time,s.recorded_metric_count,f.id,f.time_frame,f.time_frame_order,";
        sql += "f.latest_elliot_label,f.latest_sub_elliot_index,f.latest_sub_elliot_label,";
        sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_org_elliot_label", "f.");
        sql += ",f.is_wave_uptrend,f.is_buy,f.is_wave_confirmed,";
        sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_is_added", "f.");
        sql += ",f.latest_point_time,f.latest_point_rate,o.anchor_time_frame,o.capture_phase,";
        sql += "o.time_frame_count,o.analysis_version,o.analysis_input_hash,f.is_anchor_time_frame";
        if (!fromMarkersOnly) {
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "is_ema200_buy", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "is_ema200_sell", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "is_price_movement_valid", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "price_movement_level", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "price_movement_activity_ratio", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_org_elliot_index", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "previous_motive_sub_elliot_index", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_pips_diff", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_fibonacci_percent", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_fibonacci_expansion_percent", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "latest_point_jst_time", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "gmma_trend_count", "f.") + ",";
            sql += M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "gmma_cross_count", "f.");
            sql += "," + JpyPipConversionDao::projection(fromObservationColumns, "o.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_info_status", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_wave_index", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_wave_label", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_is_uptrend", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_pips_diff", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_ratio_status", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_ratio_type", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_ratio", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_start_time", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_end_time", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_start_rate", "f.");
            sql += "," + M5ObservationSqlBuilder::optionalColumn(fromFrameColumns, "parent_end_rate", "f.");
        }

        sql += "," + M5ObservationSqlBuilder::optionalColumn(fromObservationColumns, "snapshot_hash", "o.");
        sql += ",s.original_run_uid";
        if (hourly) {
            // 直近2時間・時刻のずれた区間は全件残し、境界での代表交替に備える。
            sql += " FROM ranked s JOIN zigzag_elliot_observations o ON o.id=s.id ";
            sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=CASE ";
            sql += "WHEN s.hourly_rank=1 OR s.offset_sec<>0 OR s.anchor_bar_time/3600>=?7/3600-1 ";
            sql += "THEN s.id ELSE NULL END ";
        } else {
            sql += " FROM selected s JOIN zigzag_elliot_observations o ON o.id=s.id ";
            sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=o.id ";
        }

        // 子行はreadFrameでtime_frame_orderの位置に格納するため、親観測の順序だけを指定する。
        sql += "ORDER BY s.anchor_bar_time,s.id";

        return sql;
    }

    /**
     * マーカーの全列を同じ順序で直列化する。欠損値と空文字、価格の微差を区別する。
     * JSON関数のない環境では通常読込に戻す。
     */
    static string buildSymbolSql(const string fromMarkerSql) {
        string sql = "WITH markerRows(obs,run,bar,jst,captured,metrics,frame,tf,ord,wave,subIdx,subLabel,original,";
        sql += "up,buy,confirmed,added,pointTime,rate,anchor,phase,frames,version,inputs,isAnchor,snapshot,uid) ";
        sql += "AS MATERIALIZED (" + fromMarkerSql + "), stamp AS (SELECT group_concat(item,'') FROM (";
        sql += "SELECT json_array(obs,run,bar,jst,captured,metrics,frame,tf,ord,wave,subIdx,subLabel,original,";
        sql += "up,buy,confirmed,added,pointTime,CASE WHEN rate IS NULL THEN NULL ELSE printf('%!.26g',rate) END,";
        sql += "anchor,phase,frames,version,inputs,isAnchor,snapshot,uid) AS item FROM markerRows ORDER BY bar,obs,ord,frame)) ";

        // 観測行の時刻は必ず正数。時刻NULLの照合行を先に返し、不一致時は同じ結果を続けて読む。
        sql += "SELECT NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,";
        sql += "NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,stamp.* FROM stamp ";
        sql += "UNION ALL SELECT markerRows.*,NULL FROM markerRows ORDER BY 3,1";

        return sql;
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
     * 未実装の旧列をSQL NULLへ置き換える。
     */
    static string optionalColumn(const string fromColumns, const string fromName, const string fromAlias) {
        if (StringFind(fromColumns, "," + fromName + ",") < 0) {
            return "NULL";
        }

        return fromAlias + fromName;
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
