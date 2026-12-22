//+------------------------------------------------------------------+
//|                                            M5EaTradeEventDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_TRADEEVENTDAO_MQH
#define MSTNGM5EA_PERSISTENCE_TRADEEVENTDAO_MQH

#include <MstngEaCommon\Persistence\EaTradeEventDao.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaSql.mqh>

/**
 * M5 EAのTradeEventの保存先と読込処理を指定する。
 */
class M5EaTradeEventDao : public EaTradeEventDao<M5EaDbProfile> {
};

#endif
