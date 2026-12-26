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
     * 各時間の開始枠を選び、M5境界のずれた時間帯は検査用に残す。
     */
    static string ranked() {
        return ", ranked AS (SELECT selected.*,MAX(anchor_bar_time%300) OVER (PARTITION BY anchor_bar_time/3600) AS offset_sec FROM selected) ";
    }

    /**
     * 表示用の時間足を結合し、代表以外の親観測も残す。
     */
    static string joinFrames() {
        // 直近2時間・時刻のずれた区間は従来の差分照合用に全件残す。
        string sql = " FROM ranked s JOIN zigzag_elliot_observations o ON o.id=s.id ";
        sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=CASE ";
        sql += "WHEN s.anchor_bar_time%3600=0 OR s.offset_sec<>0 OR s.anchor_bar_time/3600>=?7/3600-1 ";
        sql += "THEN s.id ELSE NULL END ";

        return sql;
    }
};

#endif // MSTNG_M5_OBSERVATION_HOURLY_SQL_MQH
