//+------------------------------------------------------------------+
//|                                              H1EaTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_TRADE_POLICY_MQH
#define MSTNGH1EA_TRADE_POLICY_MQH

#include <MstngEaCommon\Runtime\EaTradeProfileBuilder.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTradePolicy.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>

/**
 * H1の取引時間足・運用ロガーと保存識別子を指定する。
 */
class H1EaTradePolicy : public EaZigZagTradePolicy<H1EaOperationLogger> {
public:
    /**
     * トレイルと決済理由にH1を使用する。
     */
    H1EaTradePolicy() : EaZigZagTradePolicy<H1EaOperationLogger>(PERIOD_H1) {
    }

    /**
     * 再起動時の照合に使う既存H1識別子を設定する。
     */
    static void profile(EaTradeProfile &fromProfile) {
        EaTradeProfileBuilder::build(fromProfile, PERIOD_H1);
    }
};

#endif
