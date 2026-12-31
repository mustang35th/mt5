//+------------------------------------------------------------------+
//|                               ZigZagElliotPointDetailColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_POINT_DETAIL_COLUMNS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_POINT_DETAIL_COLUMNS_MQH

/**
 * 観測テーブルの最新ポイント詳細列を新規作成・既存DB更新の両方に提供する。
 */
class ZigZagElliotPointDetailColumns {
public:
    /**
     * 列名と型・制約を同一の順序で返す。
     */
    static bool load(string &fromNames[], string &fromDefinitions[]) {
        string columnNames[] = {
            "latest_point_bar_index",
            "latest_point_time_next",
            "latest_point_wave_bars_from_start",
            "latest_point_is_peak",
            "latest_point_pips_diff",
            "latest_point_fibonacci_percent",
            "latest_point_fibo_depth_zone",
            "latest_point_fibo_depth_zone_label",
            "latest_point_fibonacci_expansion_percent",
            "latest_point_is_elliot_alphabet",
            "latest_point_org_elliot_index",
            "latest_point_org_elliot_label",
            "latest_point_is_correct"
        };
        string columnDefinitions[] = {
            "INTEGER",
            "INTEGER",
            "INTEGER",
            "INTEGER CHECK(latest_point_is_peak IS NULL OR latest_point_is_peak IN (0, 1))",
            "REAL",
            "REAL",
            "INTEGER",
            "TEXT",
            "REAL",
            "INTEGER CHECK(latest_point_is_elliot_alphabet IS NULL OR latest_point_is_elliot_alphabet IN (0, 1))",
            "INTEGER",
            "TEXT",
            "INTEGER CHECK(latest_point_is_correct IS NULL OR latest_point_is_correct IN (0, 1))"
        };

        int count = ArraySize(columnNames);

        return count == ArraySize(columnDefinitions)
            && ArrayCopy(fromNames, columnNames) == count
            && ArrayCopy(fromDefinitions, columnDefinitions) == count;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_POINT_DETAIL_COLUMNS_MQH
