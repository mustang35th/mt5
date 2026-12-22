//+------------------------------------------------------------------+
//|                                           M15EaTradeEventDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_TRADEEVENTDAO_MQH
#define MSTNGM15EA_PERSISTENCE_TRADEEVENTDAO_MQH

#include <MstngEaCommon\Persistence\EaTradeEventDao.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM15Ea\Persistence\M15EaSql.mqh>

/**
 * M15 EAのTradeEventの保存先と読込処理を指定する。
 */
class M15EaTradeEventDao : public EaTradeEventDao<M15EaDbProfile> {
};

#endif
