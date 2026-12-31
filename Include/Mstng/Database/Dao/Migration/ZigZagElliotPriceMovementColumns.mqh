//+------------------------------------------------------------------+
//|                             ZigZagElliotPriceMovementColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH

/**
 * 通常・補正後アラートと観測の時間足テーブルで共有する値動き列。
 */
class ZigZagElliotPriceMovementColumns {
public:
    /**
     * 全列を同じ順序で返す。配列を準備できない場合は移行を開始しない。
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

#endif // MSTNG_ZIG_ZAG_ELLIOT_PRICE_MOVEMENT_COLUMNS_MQH
