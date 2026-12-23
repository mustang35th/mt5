//+------------------------------------------------------------------+
//|                                                H1EaRunEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ENTITY_H1_EA_RUN_ENTITY_MQH
#define MSTNG_DATABASE_ENTITY_H1_EA_RUN_ENTITY_MQH

#include <MstngEaCommon\Persistence\EaRunEntity.mqh>

/**
 * H1 EA Runの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct H1EaRunEntity : EaRunEntity {
    /**
     * 新規Runの基準足をH1に固定する。
     */
    H1EaRunEntity() {
        this.reset();
    }

    /**
     * 再利用時もH1の初期値に戻す。
     */
    void reset() {
        this.resetFor(PERIOD_H1);
    }
};

#endif
