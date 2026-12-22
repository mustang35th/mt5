//+------------------------------------------------------------------+
//|                                                  M15EaRunDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_RUNDAO_MQH
#define MSTNGM15EA_PERSISTENCE_RUNDAO_MQH

#include <MstngEaCommon\Persistence\EaRunDao.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM15Ea\Persistence\M15EaRunEntity.mqh>
#include <MstngM15Ea\Persistence\M15EaSql.mqh>

/**
 * M15 EAのRunの保存先と読込処理を指定する。
 */
class M15EaRunDao : public EaRunDao<M15EaDbProfile, M15EaRunEntity> {
};

#endif
