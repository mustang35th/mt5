//+------------------------------------------------------------------+
//|                             CurrencyStrengthDatabaseDefaults.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH
#define MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH

/** 年を付ける前の通貨強弱DB名。 */
#define CURRENCY_STRENGTH_DATABASE_FILE "mstng-currency-strength.sqlite"

/** 独自DB名を含め、保存・参照はM5足のサーバー年で分割する。 */
#define CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR true

#endif // MSTNG_CURRENCY_STRENGTH_DATABASE_DEFAULTS_MQH
