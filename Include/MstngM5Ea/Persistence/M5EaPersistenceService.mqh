//+------------------------------------------------------------------+
//|                                       M5EaPersistenceService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_PERSISTENCESERVICE_MQH
#define MSTNGM5EA_PERSISTENCE_PERSISTENCESERVICE_MQH

#include <MstngEaCommon\Persistence\EaPersistenceService.mqh>
#include <MstngM5Ea\Persistence\M5EaDatabaseContext.mqh>

/**
 * M5 EAの専用DBでRun・判定・取引の保存と復元を行う。
 */
class M5EaPersistenceService : public EaPersistenceService<M5EaDbProfile, M5EaRunEntity, M5EaDecisionEntity> {
protected:
    /**
     * 時間足別のログ出力元を維持して保存失敗を記録する。
     */
    virtual bool fail(const string fromReason) override {
        return this.recordFailure(__FUNCTION__, fromReason);
    }
};

#endif
