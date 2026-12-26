//+------------------------------------------------------------------+
//|                                          M5ObservationColumn.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_COLUMN_MQH
#define MSTNG_M5_OBSERVATION_COLUMN_MQH

/**
 * M5ObservationSqlBuilder::buildRecordsSqlが返す一覧・詳細の取得列位置（0始まり）。
 * 一覧は共通列の直後に照合キーを持つ。
 */
enum ENUM_M5_OBSERVATION_COLUMN {
    // 観測と時間足の共通列。
    M5_OBS_COL_ID = 0,
    M5_OBS_COL_RUN_ID = 1,
    M5_OBS_COL_BAR_TIME = 2,
    M5_OBS_COL_JST_TIME = 3,
    M5_OBS_COL_CAPTURE_TIME = 4,
    M5_OBS_COL_METRICS_COUNT = 5,
    M5_OBS_COL_FRAME_ID = 6,
    M5_OBS_COL_TIME_FRAME = 7,
    M5_OBS_COL_FRAME_ORDER = 8,
    M5_OBS_COL_MAIN_WAVE = 9,
    M5_OBS_COL_SUB_INDEX = 10,
    M5_OBS_COL_SUB_WAVE = 11,
    M5_OBS_COL_ORIGINAL_WAVE = 12,
    M5_OBS_COL_UP_TREND = 13,
    M5_OBS_COL_BUY = 14,
    M5_OBS_COL_CONFIRMED = 15,
    M5_OBS_COL_ADDED = 16,
    M5_OBS_COL_POINT_TIME = 17,
    M5_OBS_COL_POINT_RATE = 18,
    M5_OBS_COL_ANCHOR_TIME_FRAME = 19,
    M5_OBS_COL_CAPTURE_PHASE = 20,
    M5_OBS_COL_FRAME_COUNT = 21,
    M5_OBS_COL_ANALYSIS_VERSION = 22,
    M5_OBS_COL_ANALYSIS_HASH = 23,
    M5_OBS_COL_ANCHOR_FLAG = 24,

    // 詳細だけに含まれる時間足の追加情報。
    M5_OBS_COL_EMA200_BUY = 25,
    M5_OBS_COL_EMA200_SELL = 26,
    M5_OBS_COL_MOVEMENT_VALID = 27,
    M5_OBS_COL_MOVEMENT_LEVEL = 28,
    M5_OBS_COL_ACTIVITY_RATIO = 29,
    M5_OBS_COL_ORIGINAL_INDEX = 30,
    M5_OBS_COL_PREVIOUS_MOTIVE_SUB_INDEX = 31,
    M5_OBS_COL_PIPS_DIFF = 32,
    M5_OBS_COL_FIBONACCI = 33,
    M5_OBS_COL_FIBONACCI_EXPANSION = 34,
    M5_OBS_COL_POINT_JST_TIME = 35,
    M5_OBS_COL_GMMA_TREND = 36,
    M5_OBS_COL_GMMA_CROSS = 37,

    // JPY換算6列の先頭。列内の順序はJpyPipConversionDaoで管理する。
    M5_OBS_COL_JPY_START = 38,

    // 親波の保存値。
    M5_OBS_COL_PARENT_STATUS = 44,
    M5_OBS_COL_PARENT_INDEX = 45,
    M5_OBS_COL_PARENT_LABEL = 46,
    M5_OBS_COL_PARENT_UP_TREND = 47,
    M5_OBS_COL_PARENT_PIPS = 48,
    M5_OBS_COL_PARENT_RATIO_STATUS = 49,
    M5_OBS_COL_PARENT_RATIO_TYPE = 50,
    M5_OBS_COL_PARENT_RATIO = 51,
    M5_OBS_COL_PARENT_START_TIME = 52,
    M5_OBS_COL_PARENT_END_TIME = 53,
    M5_OBS_COL_PARENT_START_RATE = 54,
    M5_OBS_COL_PARENT_END_RATE = 55,

    // 詳細の照合キー。
    M5_OBS_COL_DETAIL_HASH = 56,
    M5_OBS_COL_DETAIL_RUN_UID = 57,

    // 一覧の照合キー。
    M5_OBS_COL_SUMMARY_HASH = 25,
    M5_OBS_COL_SUMMARY_RUN_UID = 26,

    // 移動候補では時間足の列を取得しない。
    M5_OBS_COL_NAV_ANCHOR_TIME_FRAME = 6,
    M5_OBS_COL_NAV_CAPTURE_PHASE = 7,
    M5_OBS_COL_NAV_FRAME_COUNT = 8,
    M5_OBS_COL_NAV_ANALYSIS_VERSION = 9,
    M5_OBS_COL_NAV_ANALYSIS_HASH = 10,
    M5_OBS_COL_NAV_HASH = 11,
    M5_OBS_COL_NAV_RUN_UID = 12
};

#endif // MSTNG_M5_OBSERVATION_COLUMN_MQH
