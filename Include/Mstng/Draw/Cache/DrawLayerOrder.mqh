//+------------------------------------------------------------------+
//|                                               DrawLayerOrder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_LAYER_ORDER_MQH
#define MSTNG_DRAW_LAYER_ORDER_MQH

#include <Mstng\Common\DrawWorkload.mqh>

/**
 * チャートの下層に新規オブジェクトを作った場合、次の分析描画で前面の順序を復元する。
 */
class DrawLayerOrder {
public:
    /**
     * 同一描画内の生成要求を一度にまとめる。
     */
    static void invalidate(const ENUM_DRAW_FRONT_REASON fromReason = frontRetry) {
        DrawWorkload::recordFront(fromReason, !pending);
        pending = true;
    }

    /**
     * 初回または前回の復元後に生成があれば要求を取り出す。
     */
    static bool take() {
        bool restore = pending;
        pending = false;

        return restore;
    }

private:
    /** 前面の復元待ち */
    static bool pending;
};

bool DrawLayerOrder::pending = true;

#endif // MSTNG_DRAW_LAYER_ORDER_MQH
