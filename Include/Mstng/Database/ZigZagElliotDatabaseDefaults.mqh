//+------------------------------------------------------------------+
//|                                 ZigZagElliotDatabaseDefaults.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_DATABASE_DEFAULTS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_DATABASE_DEFAULTS_MQH

#include <Mstng\Database\DatabaseYearDefaults.mqh>

/** LIVEで年別フォルダを使用する既定値。 */
#define ZZE_DATABASE_YEARLY true

/** 最初の分割対象となるサーバー年。 */
#define ZZE_DATABASE_FIRST_YEAR MSTNG_DATABASE_FIRST_FOLDER_YEAR

/** 保存側と読込側で共有する既定のファイル名。 */
#define ZZE_DATABASE_ALERT "mstng-zigzag-elliot-alert.sqlite"
#define ZZE_DATABASE_M5_OBSERVATION "mstng-zigzag-elliot-m5-observation.sqlite"
#define ZZE_DATABASE_CORRECTION_LIVE "mstng-zigzag-elliot-correction-live.sqlite"
#define ZZE_DATABASE_CORRECTION_TEST "mstng-zigzag-elliot-correction-test.sqlite"

#endif // MSTNG_ZIG_ZAG_ELLIOT_DATABASE_DEFAULTS_MQH
