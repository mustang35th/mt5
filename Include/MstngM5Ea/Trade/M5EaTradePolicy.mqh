//+------------------------------------------------------------------+
//|                                              M5EaTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_TRADE_POLICY_MQH
#define MSTNGM5EA_TRADE_POLICY_MQH

#include <MstngEaCommon\Runtime\EaTradeProfileBuilder.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTradePolicy.mqh>
#include <MstngM5Ea\Runtime\M5EaOperationLogger.mqh>

/**
 * M5の取引時間足・運用ロガーと保存識別子を指定する。
 */
class M5EaTradePolicy : public EaZigZagTradePolicy<M5EaOperationLogger> {
public:
    /**
     * トレイルと決済理由にM5を使用する。
     */
    M5EaTradePolicy() : EaZigZagTradePolicy<M5EaOperationLogger>(PERIOD_M5) {
    }

    /**
     * Configで検証済みのトレイル余白を設定する。
     */
    void setTrailStopLossBufferPips(const double fromBufferPips) {
        this.trailStopLossBufferPips = fromBufferPips;
    }

    /**
     * 再起動時の照合に使うM5専用識別子を設定する。
     */
    static void profile(EaTradeProfile &fromProfile) {
        EaTradeProfileBuilder::build(fromProfile, PERIOD_M5);
    }
};

#endif
