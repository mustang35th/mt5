//+------------------------------------------------------------------+
//|                                         H1EaTradeEventEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ENTITY_H1_EA_TRADE_EVENT_ENTITY_MQH
#define MSTNG_DATABASE_ENTITY_H1_EA_TRADE_EVENT_ENTITY_MQH

#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>

/**
 * H1 EA TradeEventの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct H1EaTradeEventEntity : EaTradeEventFields {
    /** トレイル評価対象H1バー時刻。 */
    long h1BarTime;

    /**
     * 未取得値と有効な0を区別して初期化する。
     */
    H1EaTradeEventEntity() {
        this.reset();
    }

    /**
     * 保存前の未取得状態へ戻す。
     */
    void reset() {
        this.resetFields();
        this.h1BarTime = 0;
    }
};

#endif
