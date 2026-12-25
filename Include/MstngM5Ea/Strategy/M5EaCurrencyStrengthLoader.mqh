//+------------------------------------------------------------------+
//|                                   M5EaCurrencyStrengthLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_STRATEGY_M5EACURRENCYSTRENGTHLOADER_MQH
#define MSTNGM5EA_STRATEGY_M5EACURRENCYSTRENGTHLOADER_MQH

#include <MstngEaCommon\Strategy\EaCurrencyStrengthLoader.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>

/**
 * M5単体版と統合EAで従来の呼び出し名を維持する。
 */
class M5EaCurrencyStrengthLoader : public EaCurrencyStrengthLoader {
};

#endif // MSTNGM5EA_STRATEGY_M5EACURRENCYSTRENGTHLOADER_MQH
