//+------------------------------------------------------------------+
//|                                                M5EaRunEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_PERSISTENCE_RUNENTITY_MQH
#define MSTNGM5EA_PERSISTENCE_RUNENTITY_MQH

#include <MstngEaCommon\Persistence\EaRunEntity.mqh>

/**
 * M5 EA Runの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct M5EaRunEntity : EaRunEntity {
    /**
     * 新規Runの基準足をM5に固定する。
     */
    M5EaRunEntity() {
        this.reset();
    }

    /**
     * 再利用時もM5の初期値に戻す。
     */
    void reset() {
        this.resetFor(PERIOD_M5);
    }
};

#endif
