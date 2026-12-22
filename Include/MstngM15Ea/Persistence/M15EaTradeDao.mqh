//+------------------------------------------------------------------+
//|                                                M15EaTradeDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_TRADEDAO_MQH
#define MSTNGM15EA_PERSISTENCE_TRADEDAO_MQH

#include <MstngEaCommon\Persistence\EaTradeDao.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM15Ea\Persistence\M15EaSql.mqh>

/**
 * M15 EAのTradeの保存先と読込処理を指定する。
 */
class M15EaTradeDao : public EaTradeDao<M15EaDbProfile> {
};

#endif
