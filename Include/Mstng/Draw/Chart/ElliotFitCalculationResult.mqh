//+------------------------------------------------------------------+
//|                                   ElliotFitCalculationResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_CALCULATION_RESULT_MQH
#define MSTNG_ELLIOT_FIT_CALCULATION_RESULT_MQH

/**
 * 上下FITで算出した表示範囲の扱い。
 */
enum ENUM_ELLIOT_FIT_RESULT {
    elliotFitFailed,
    elliotFitReused,
    elliotFitMoved,
    elliotFitApply
};

/**
 * 表示位置と価格軸をまとめて渡し、横移動と固定範囲の再適用を区別する。
 */
struct ElliotFitCalculationResult {
    /** 計算結果。 */
    ENUM_ELLIOT_FIT_RESULT status;

    /** 適用する価格下限。 */
    double fixedMin;

    /** 適用する価格上限。 */
    double fixedMax;

    /** 左端のバー番号。 */
    int firstVisibleBar;

    /** 表示バー数。 */
    int visibleBars;

    /** メインチャートの高さ。 */
    int chartHeight;
};

#endif // MSTNG_ELLIOT_FIT_CALCULATION_RESULT_MQH
