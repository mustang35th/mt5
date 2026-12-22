//+------------------------------------------------------------------+
//|                                         M15EaDatabaseContext.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_DATABASECONTEXT_MQH
#define MSTNGM15EA_PERSISTENCE_DATABASECONTEXT_MQH

#include <MstngEaCommon\Persistence\EaDatabaseContext.mqh>
#include <MstngM15Ea\Persistence\M15EaDecisionDao.mqh>
#include <MstngM15Ea\Persistence\M15EaRunDao.mqh>
#include <MstngM15Ea\Persistence\M15EaTradeDao.mqh>
#include <MstngM15Ea\Persistence\M15EaTradeEventDao.mqh>

/**
 * M15 EAの専用スキーマで接続と照合を行う。
 */
class M15EaDatabaseContext : public EaDatabaseContext<M15EaDbProfile, M15EaRunEntity, M15EaDecisionEntity> {
};

#endif
