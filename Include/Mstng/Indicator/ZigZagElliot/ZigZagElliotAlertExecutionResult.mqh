//+------------------------------------------------------------------+
//|                             ZigZagElliotAlertExecutionResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ALERT_EXECUTION_RESULT_MQH
#define MSTNG_ZZE_ALERT_EXECUTION_RESULT_MQH

#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotEntryBackground.mqh>

/**
 * 1回のアラート判定からチャートへ渡す背景と再試行の判断材料。
 * 補正待ちを再試行する時間足・実行環境は呼出元で判断する。
 */
struct ZigZagElliotAlertExecutionResult {
    /** M1・M5に反映する背景。 */
    ElliotEntryBackgroundResult background;

    /** 補正分析の準備が完了していない場合true。 */
    bool correctionPending;
};

#endif // MSTNG_ZZE_ALERT_EXECUTION_RESULT_MQH
