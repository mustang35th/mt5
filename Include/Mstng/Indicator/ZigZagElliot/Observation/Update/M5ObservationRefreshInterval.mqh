//+------------------------------------------------------------------+
//|                                 M5ObservationRefreshInterval.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_REFRESH_INTERVAL_MQH
#define MSTNG_M5_OBSERVATION_REFRESH_INTERVAL_MQH

/** 通常時に表示範囲を確認する最短間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_RANGE_CHECK_MS = 3000;

/** テスターで同じ足を表示中に範囲を再確認する間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_TESTER_CHECK_MS = 1000;

/** チャートごとに分散する保存観測の定期読込間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_POLL_MS = 15000;

/** 連続スクロール中の読込試行の最短間隔（ミリ秒）。 */
const ulong M5_OBSERVATION_SCROLL_RETRY_MS = 250;

/** 可視範囲のキャッシュを再利用できる期間（ミリ秒）。 */
const ulong M5_OBSERVATION_RANGE_CACHE_MS = 30000;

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
