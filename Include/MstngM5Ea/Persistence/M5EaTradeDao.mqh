//+------------------------------------------------------------------+
//|                                                 M5EaTradeDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_TRADEDAO_MQH
#define MSTNGM5EA_PERSISTENCE_TRADEDAO_MQH

#include <MstngEaCommon\Persistence\EaTradeDao.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaSql.mqh>

/**
 * M5 EAのTradeの保存先と読込処理を指定する。
 */
class M5EaTradeDao : public EaTradeDao<M5EaDbProfile> {
};

#endif
