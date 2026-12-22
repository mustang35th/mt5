//+------------------------------------------------------------------+
//|                                             M15EaDecisionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_DECISIONDAO_MQH
#define MSTNGM15EA_PERSISTENCE_DECISIONDAO_MQH

#include <MstngEaCommon\Persistence\EaDecisionDao.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM15Ea\Persistence\M15EaDecisionEntity.mqh>
#include <MstngM15Ea\Persistence\M15EaSql.mqh>

/**
 * M15 EAのDecisionの保存先と読込処理を指定する。
 */
class M15EaDecisionDao : public EaDecisionDao<M15EaDbProfile, M15EaDecisionEntity> {
};

#endif
