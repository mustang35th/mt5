//+------------------------------------------------------------------+
//|                                          M5EaDatabaseContext.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_DATABASECONTEXT_MQH
#define MSTNGM5EA_PERSISTENCE_DATABASECONTEXT_MQH

#include <MstngEaCommon\Persistence\EaDatabaseContext.mqh>
#include <MstngM5Ea\Persistence\M5EaDecisionDao.mqh>
#include <MstngM5Ea\Persistence\M5EaRunDao.mqh>
#include <MstngM5Ea\Persistence\M5EaTradeDao.mqh>
#include <MstngM5Ea\Persistence\M5EaTradeEventDao.mqh>

/**
 * M5 EAの専用スキーマで接続と照合を行う。
 */
class M5EaDatabaseContext : public EaDatabaseContext<M5EaDbProfile, M5EaRunEntity, M5EaDecisionEntity> {
};

#endif
