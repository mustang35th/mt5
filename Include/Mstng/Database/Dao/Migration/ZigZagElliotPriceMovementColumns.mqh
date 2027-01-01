//+------------------------------------------------------------------+
//|                             ZigZagElliotPriceMovementColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertTimeFrame.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH
#define MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH

/**
 * 値動きの列名と型・制約を時間足の保存順で提供する。
 */
class ZigZagElliotPriceMovementColumns {
public:
    /**
     * 列名と定義の両方を準備できた場合だけ成功とする。
     */
    static bool load(string &fromNames[], string &fromDefinitions[]) {
        string columnNames[] = {
            "is_price_movement_valid",
            "price_movement_level",
            "price_movement_average_range_pips",
            "price_movement_reference_atr_pips",
            "price_movement_activity_ratio",
            "is_price_movement_spread_valid",
            "price_movement_range_spread_ratio",
            "price_movement_reference_bar_time"
        };
        string columnDefinitions[] = {
            "INTEGER NOT NULL DEFAULT 0 CHECK(is_price_movement_valid IN (0, 1))",
            "INTEGER NOT NULL DEFAULT 0 CHECK(price_movement_level IN (0, 1, 2, 3))",
            "REAL NOT NULL DEFAULT 0",
            "REAL NOT NULL DEFAULT 0",
            "REAL NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0 CHECK(is_price_movement_spread_valid IN (0, 1))",
            "REAL NOT NULL DEFAULT 0",
            "INTEGER NOT NULL DEFAULT 0"
        };

        int count = ArraySize(columnNames);

        return count == ArraySize(columnDefinitions)
            && ArrayCopy(fromNames, columnNames) == count
            && ArrayCopy(fromDefinitions, columnDefinitions) == count;
    }
};

#endif // MSTNG_DATABASE_COLUMNS_ZIGZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH
