//+------------------------------------------------------------------+
//|                                       M5ObservationHourlySql.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_HOURLY_SQL_MQH
#define MSTNG_M5_OBSERVATION_HOURLY_SQL_MQH

/**
 * H1表示で保持するM5親観測と時間足行の結合条件を定義する。
 */
class M5ObservationHourlySql {
public:
    /**
     * 取得時刻とIDで各時間の代表を決定する。
     */
    static string ranked() {
        // M5の件数と補正照合用の親行を維持し、代表選択はH1ObservationRepresentativeCacheと揃える。
        // 代表を決める時刻順を同じ時間帯のずれ検出にも利用できるよう、時間帯だけの集計を先に記述する。
        string sql = ", ranked AS (SELECT selected.*,MAX(anchor_bar_time%300) OVER (PARTITION BY anchor_bar_time/3600) AS offset_sec,";
        sql += "ROW_NUMBER() OVER (PARTITION BY anchor_bar_time/3600 ";
        sql += "ORDER BY CASE WHEN recorded_capture_time>0 THEN recorded_capture_time ELSE anchor_bar_time END DESC,";
        sql += "id DESC) AS hourly_rank FROM selected) ";

        return sql;
    }

    /**
     * 表示用の時間足を結合し、代表以外の親観測も残す。
     */
    static string joinFrames() {
        // 直近2時間・時刻のずれた区間は全件残し、境界での代表交替に備える。
        string sql = " FROM ranked s JOIN zigzag_elliot_observations o ON o.id=s.id ";
        sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=CASE ";
        sql += "WHEN s.hourly_rank=1 OR s.offset_sec<>0 OR s.anchor_bar_time/3600>=?7/3600-1 ";
        sql += "THEN s.id ELSE NULL END ";

        return sql;
    }
};

#endif // MSTNG_M5_OBSERVATION_HOURLY_SQL_MQH
