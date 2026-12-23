//+------------------------------------------------------------------+
//|                                              H1EaTradeEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ENTITY_H1_EA_TRADE_ENTITY_MQH
#define MSTNG_DATABASE_ENTITY_H1_EA_TRADE_ENTITY_MQH

#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * H1 EA Tradeの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct H1EaTradeEntity : EaTradeStateFields {
    /** 最後にトレイル評価を完了したH1バー時刻。 */
    long lastTrailEvaluatedH1BarTime;

    /** トレイル候補を登録・復元した評価H1バー時刻。初期SL復元ではNULL。 */
    long pendingStopLossH1BarTime;

    /** 自EA actionで最後に反映確認した候補の評価H1バー時刻。 */
    long lastAppliedTrailH1BarTime;

    /**
     * 未取得値と有効な0を区別して初期化する。
     */
    H1EaTradeEntity() {
        this.reset();
    }

    /**
     * 保存前の未取得状態へ戻す。
     */
    void reset() {
        this.resetFields();
        this.lastTrailEvaluatedH1BarTime = 0;
        this.pendingStopLossH1BarTime = 0;
        this.lastAppliedTrailH1BarTime = 0;
    }
};

#endif
