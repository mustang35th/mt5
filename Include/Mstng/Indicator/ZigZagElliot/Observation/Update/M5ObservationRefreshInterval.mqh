//+------------------------------------------------------------------+
//|                                 M5ObservationRefreshInterval.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_REFRESH_INTERVAL_MQH
#define MSTNG_M5_OBSERVATION_REFRESH_INTERVAL_MQH

/** 保存観測を差分読込から全件読込に切り替える間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_FULL_REFRESH_MS = 60000;

/** 全範囲取得後にDB・対象M5とも変化がない場合の再照合間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_UNCHANGED_REFRESH_MS = 300000;

/** H1表示でDB更新番号・対象M5・表示範囲が変わらない場合の全範囲再照合間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_H1_UNCHANGED_REFRESH_MS = 900000;

/** 保存観測の通貨強弱を全件再取得する間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_STRENGTH_REFRESH_MS = 60000;

/** 同じ観測の補正DBを再確認する間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_CORRECTION_CHECK_MS = 60000;

#endif // MSTNG_M5_OBSERVATION_REFRESH_INTERVAL_MQH
