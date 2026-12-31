//+------------------------------------------------------------------+
//|                                   ZigZagElliotUpdateInterval.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_UPDATE_INTERVAL_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_UPDATE_INTERVAL_MQH

/** 画面変更をまとめる時間と高速タイマーの周期（ミリ秒）。 */
const int ZZE_CHART_CHANGE_MS = 100;

/** 背面の画面変更を高速タイマーの周期ごとに分散する組数。 */
const int ZZE_CHART_CHANGE_GROUPS = 4;

/** 通常タイマーの更新周期と代替タイマーの間隔（秒）。 */
const int ZZE_TIMER_SECONDS = 1;

/** 日本時間軸と順位帯の更新を保留する経過時間（ミリ秒）。 */
const int ZZE_AUXILIARY_BUDGET_MS = 50;

/** 保存表示の定期確認を保留する経過時間（ミリ秒）。 */
const int ZZE_DISPLAY_BUDGET_MS = 100;

/** 待機時の上下FIT再確認と処理時間ラベルを保留する経過時間（ミリ秒）。 */
const int ZZE_IDLE_BUDGET_MS = 200;

/** 通常タイマー完了後にOnCalculateで分析補完を許可するまでの時間（ミリ秒）。 */
const int ZZE_CALCULATE_FALLBACK_MS = 5000;

/** ビジュアルテスターで自動復帰を確認する周期（秒）。 */
const int ZZE_PANEL_TIMER_SECONDS = 1;

/** 通常チャートの分析開始時刻を1秒ずつ分散する周期（秒）。 */
const int ZZE_SLOT_SECONDS = 5;

/** 通常版・MonitorのM1で順位または補正の準備を待つときの最短再試行間隔（秒）。 */
const int ZZE_M1_RETRY_SECONDS = 5;

/** M1の分析間隔（秒）。 */
const int ZZE_M1_ANALYSIS_SECONDS = 15;

/** M5の分析間隔（秒）。 */
const int ZZE_M5_ANALYSIS_SECONDS = 20;

/** M15の分析間隔（秒）。 */
const int ZZE_M15_ANALYSIS_SECONDS = 25;

/** 分析の初期間隔およびその他の時間足の分析間隔（秒）。 */
const int ZZE_DEFAULT_ANALYSIS_SECONDS = 30;

#endif // MSTNG_ZIG_ZAG_ELLIOT_UPDATE_INTERVAL_MQH
