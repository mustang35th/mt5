//+------------------------------------------------------------------+
//|                                      M15EaPersistenceService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_PERSISTENCESERVICE_MQH
#define MSTNGM15EA_PERSISTENCE_PERSISTENCESERVICE_MQH

#include <MstngEaCommon\Persistence\EaPersistenceService.mqh>
#include <MstngM15Ea\Persistence\M15EaDatabaseContext.mqh>

/**
 * M15 EAの専用DBでRun・判定・取引の保存と復元を行う。
 */
class M15EaPersistenceService : public EaPersistenceService<M15EaDbProfile, M15EaRunEntity, M15EaDecisionEntity> {
protected:
    /**
     * 時間足別のログ出力元を維持して保存失敗を記録する。
     */
    virtual bool fail(const string fromReason) override {
        return this.recordFailure(__FUNCTION__, fromReason);
    }
};

#endif
