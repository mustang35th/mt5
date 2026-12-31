//+------------------------------------------------------------------+
//|                                    ElliotObservationDefaults.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_OBSERVATION_DEFAULTS_MQH
#define MSTNG_ELLIOT_OBSERVATION_DEFAULTS_MQH

/** M5・H1観測の収集と状態表示の初期値。入力名と並び順は各画面で維持する。 */
#define ZZE_OBSERVATION_TIMER_SECONDS 2
#define ZZE_OBSERVATION_DB_RETRY_SECONDS 15
#define ZZE_OBSERVATION_QUEUE_CAPACITY 672
#define ZZE_OBSERVATION_PANEL_VISIBLE true
#define ZZE_OBSERVATION_DETAIL_VISIBLE true
#define ZZE_OBSERVATION_PANEL_CORNER CORNER_LEFT_UPPER
#define ZZE_OBSERVATION_PANEL_X 12
#define ZZE_OBSERVATION_PANEL_Y 12

#endif // MSTNG_ELLIOT_OBSERVATION_DEFAULTS_MQH
