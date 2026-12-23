//+------------------------------------------------------------------+
//|                                             M15EaTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_TRADE_POLICY_MQH
#define MSTNGM15EA_TRADE_POLICY_MQH

#include <MstngEaCommon\Runtime\EaTradeProfileBuilder.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTradePolicy.mqh>
#include <MstngM15Ea\Runtime\M15EaOperationLogger.mqh>

/**
 * M15の取引時間足・運用ロガーと保存識別子を指定する。
 */
class M15EaTradePolicy : public EaZigZagTradePolicy<M15EaOperationLogger> {
public:
    /**
     * トレイルと決済理由にM15を使用する。
     */
    M15EaTradePolicy() : EaZigZagTradePolicy<M15EaOperationLogger>(PERIOD_M15) {
    }

    /**
     * 再起動時の照合に使うM15専用識別子を設定する。
     */
    static void profile(EaTradeProfile &fromProfile) {
        EaTradeProfileBuilder::build(fromProfile, PERIOD_M15);
    }
};

#endif
