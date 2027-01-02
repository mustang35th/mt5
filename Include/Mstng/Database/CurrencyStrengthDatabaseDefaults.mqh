//+------------------------------------------------------------------+
//|                             CurrencyStrengthDatabaseDefaults.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH
#define MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH

#include <Mstng\Common\File\CommonFilePaths.mqh>

/** 年を付ける前の通貨強弱DB名。 */
#define CURRENCY_STRENGTH_DATABASE_FILE "mstng-currency-strength.sqlite"

/** 試行と本生成の作業DB。従来のプリセットと同じベース名を使用する。 */
#define CURRENCY_STRENGTH_DATABASE_PILOT MSTNG_PILOT_DIRECTORY "\\mstng-currency-strength-pilot.sqlite"
#define CURRENCY_STRENGTH_DATABASE_BUILD MSTNG_BUILD_DIRECTORY "\\mstng-currency-strength-build.sqlite"

/** 独自DB名を含め、保存・参照はM5足のサーバー年で分割する。 */
#define CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR true

#endif // MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH
