//+------------------------------------------------------------------+
//|                                                   M5EaRunDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_RUNDAO_MQH
#define MSTNGM5EA_PERSISTENCE_RUNDAO_MQH

#include <MstngEaCommon\Persistence\EaRunDao.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaRunEntity.mqh>
#include <MstngM5Ea\Persistence\M5EaSql.mqh>

/**
 * M5 EAのRunの保存先と読込処理を指定する。
 */
class M5EaRunDao : public EaRunDao<M5EaDbProfile, M5EaRunEntity> {
};

#endif
