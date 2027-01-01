//+------------------------------------------------------------------+
//|                                ZigZagElliotParentWaveColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertTimeFrame.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PARENT_WAVE_COLUMNS_MQH
#define MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PARENT_WAVE_COLUMNS_MQH

/**
 * 親波の列名と型・制約を時間足の保存順で提供する。
 */
class ZigZagElliotParentWaveColumns {
public:
    /**
     * 列名と定義の両方を準備できた場合だけ成功とする。
     */
    static bool load(string &fromNames[], string &fromDefinitions[]) {
        string columnNames[] = {
            "parent_info_status",
            "parent_wave_index",
            "parent_wave_label",
            "parent_is_uptrend",
            "parent_pips_diff",
            "parent_ratio_status",
            "parent_ratio_type",
            "parent_ratio",
            "parent_start_time",
            "parent_end_time",
            "parent_start_rate",
            "parent_end_rate"
        };
        string columnDefinitions[] = {
            "TEXT CHECK(parent_info_status IS NULL OR parent_info_status IN ('NOT_APPLICABLE', 'UNAVAILABLE', 'AVAILABLE'))",
            "INTEGER",
            "TEXT",
            "INTEGER CHECK(parent_is_uptrend IS NULL OR parent_is_uptrend IN (-1, 0, 1))",
            "REAL",
            "TEXT CHECK(parent_ratio_status IS NULL OR parent_ratio_status IN ('NOT_APPLICABLE', 'UNAVAILABLE', 'AVAILABLE'))",
            "TEXT",
            "REAL",
            "INTEGER",
            "INTEGER",
            "REAL",
            "REAL"
        };

        int count = ArraySize(columnNames);

        return count == ArraySize(columnDefinitions)
            && ArrayCopy(fromNames, columnNames) == count
            && ArrayCopy(fromDefinitions, columnDefinitions) == count;
    }
};

#endif // MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PARENT_WAVE_COLUMNS_MQH
