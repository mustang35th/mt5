//+------------------------------------------------------------------+
//|                                          ZigZagElliotEaH1All.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_H1_ALL_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_H1_ALL_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <MstngH1Ea\H1EaMultiSymbolController.mqh>

/**
 * H1全通貨版の専用初期化とウォームアップを維持する。
 */
class ZigZagElliotEaH1All : public H1EaMultiSymbolController {
public:
    /**
     * H1全通貨版の既存入力を引き渡す。
     */
    bool initialize(const ZigZagElliotEaConfig &fromConfig, EaSymbolRegistry *fromRegistry = NULL) {
        this.indicatorSettings = fromConfig.indicator;

        return H1EaMultiSymbolController::initialize(fromConfig.trade.lotSize,
            fromConfig.trade.maxInitialStopLossPips, fromConfig.trade.testerTradeStartTime, fromRegistry);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_H1_ALL_MQH
