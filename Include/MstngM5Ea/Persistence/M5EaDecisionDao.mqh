//+------------------------------------------------------------------+
//|                                              M5EaDecisionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_DECISIONDAO_MQH
#define MSTNGM5EA_PERSISTENCE_DECISIONDAO_MQH

#include <MstngEaCommon\Persistence\EaDecisionDao.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaDecisionEntity.mqh>
#include <MstngM5Ea\Persistence\M5EaSql.mqh>

/**
 * M5 EAのDecisionの保存先と読込処理を指定する。
 */
class M5EaDecisionDao : public EaDecisionDao<M5EaDbProfile, M5EaDecisionEntity> {
};

#endif
