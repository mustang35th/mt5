//+------------------------------------------------------------------+
//|                                      ZigZagElliotEntryPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH

#include <Mstng\Common\H1RangeWarning.mqh>

/** 通常版とMonitorのM1初回シグナルで、同方向のH1親波の値幅をENTRY条件に使う。 */
const bool ZZE_M1_H1_RANGE_FILTER_ENABLED = true;

/** 銘柄・親波番号ごとの通常pipsの上限。統計方式（P50・P75・P90）から選ぶ。 */
const H1RangeWarningMode ZZE_M1_H1_RANGE_FILTER_MODE = H1_RANGE_WARNING_P75;

#endif // MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH
