//+------------------------------------------------------------------+
//|                                      M5ObservationProjection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_PROJECTION_MQH
#define MSTNG_M5_OBSERVATION_PROJECTION_MQH

#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>

/**
 * M5観測のマーカー・詳細と旧DBの任意列を読込側の列番号順に並べる。
 */
class M5ObservationProjection {
public:
    /**
     * マーカーは27列、詳細は追加列を含む58列を選択する。
     */
    static string selectColumns(const string fromObservationColumns, const string fromFrameColumns,
            const bool fromMarkersOnly, const bool fromNavigationOnly = false) {
        string sql = "SELECT o.id,o.run_id,o.anchor_bar_time,";
        sql += M5ObservationProjection::optionalColumn(fromObservationColumns, "anchor_jst_time", "o.");
        sql += ",s.recorded_capture_time,s.recorded_metric_count";
        if (fromNavigationOnly) {
            // 親行の検証と照合キーの列番号は一覧と共有し、時間足の列6～18・24は読まない。
            sql += ",NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL";
        } else {
            sql += ",f.id,f.time_frame,f.time_frame_order,";
            sql += "f.latest_elliot_label,f.latest_sub_elliot_index,f.latest_sub_elliot_label,";
            sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_org_elliot_label", "f.");
            sql += ",f.is_wave_uptrend,f.is_buy,f.is_wave_confirmed,";
            sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_is_added", "f.");
            sql += ",f.latest_point_time,f.latest_point_rate";
        }

        sql += ",o.anchor_time_frame,o.capture_phase,o.time_frame_count,o.analysis_version,o.analysis_input_hash";
        if (fromNavigationOnly) {
            sql += ",NULL";
        } else {
            sql += ",f.is_anchor_time_frame";
        }

        if (!fromMarkersOnly) {
            sql += M5ObservationProjection::detailColumns(fromObservationColumns, fromFrameColumns);
        }

        sql += "," + M5ObservationProjection::optionalColumn(fromObservationColumns, "snapshot_hash", "o.");
        sql += ",s.original_run_uid";

        return sql;
    }

    /**
     * 未実装の旧列をSQL NULLへ置き換える。
     */
    static string optionalColumn(const string fromColumns, const string fromName, const string fromAlias) {
        if (StringFind(fromColumns, "," + fromName + ",") < 0) {
            return "NULL";
        }

        return fromAlias + fromName;
    }

private:
    /**
     * クリック時だけ必要な分析値・換算情報・親波動を返す。
     */
    static string detailColumns(const string fromObservationColumns, const string fromFrameColumns) {
        string sql = "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "is_ema200_buy", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "is_ema200_sell", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "is_price_movement_valid", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "price_movement_level", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "price_movement_activity_ratio", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_org_elliot_index", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "previous_motive_sub_elliot_index", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_pips_diff", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_fibonacci_percent", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_fibonacci_expansion_percent", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "latest_point_jst_time", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "gmma_trend_count", "f.") + ",";
        sql += M5ObservationProjection::optionalColumn(fromFrameColumns, "gmma_cross_count", "f.");
        sql += "," + JpyPipConversionDao::projection(fromObservationColumns, "o.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_info_status", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_wave_index", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_wave_label", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_is_uptrend", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_pips_diff", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_ratio_status", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_ratio_type", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_ratio", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_start_time", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_end_time", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_start_rate", "f.");
        sql += "," + M5ObservationProjection::optionalColumn(fromFrameColumns, "parent_end_rate", "f.");

        return sql;
    }
};

#endif // MSTNG_M5_OBSERVATION_PROJECTION_MQH
