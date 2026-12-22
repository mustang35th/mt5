//+------------------------------------------------------------------+
//|                                                      H1EaSql.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1_EA_SQL_MQH
#define MSTNG_DATABASE_DAO_H1_EA_SQL_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * H1のSQL変換と読込に共通実装を使用する。スキーマの照合・移行はH1専用のままとする。
 */
class H1EaSql : public EaSql {
};

#endif
