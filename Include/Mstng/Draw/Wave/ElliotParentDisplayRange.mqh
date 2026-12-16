//+------------------------------------------------------------------+
//|                                     ElliotParentDisplayRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_DISPLAY_RANGE_MQH
#define MSTNG_ELLIOT_PARENT_DISPLAY_RANGE_MQH

/**
 * 同じ時間足内で親情報を表示する波動の範囲。
 */
enum ElliotParentDisplayRange {
    ELLIOT_PARENT_LATEST_POINT = 0, // 最新点のみ
    ELLIOT_PARENT_LATEST_WAVE = 1,  // 最新Wave内
    ELLIOT_PARENT_VISIBLE_RANGE = 2 // 表示範囲内
};

/**
 * 親情報の表示範囲が有効か判定する。
 */
bool isElliotParentDisplayRangeValid(const ElliotParentDisplayRange fromRange) {
    return fromRange == ELLIOT_PARENT_LATEST_POINT
        || fromRange == ELLIOT_PARENT_LATEST_WAVE
        || fromRange == ELLIOT_PARENT_VISIBLE_RANGE;
}

#endif // MSTNG_ELLIOT_PARENT_DISPLAY_RANGE_MQH
