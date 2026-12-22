//+------------------------------------------------------------------+
//|                                               M15EaRunEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_RUNENTITY_MQH
#define MSTNGM15EA_PERSISTENCE_RUNENTITY_MQH

#include <MstngEaCommon\Persistence\EaRunEntity.mqh>

/**
 * M15 EA Runの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct M15EaRunEntity : EaRunEntity {
    /**
     * 新規Runの基準足をM15に固定する。
     */
    M15EaRunEntity() {
        this.reset();
    }

    /**
     * 再利用時もM15の初期値に戻す。
     */
    void reset() {
        this.resetFor(PERIOD_M15);
    }
};

#endif
