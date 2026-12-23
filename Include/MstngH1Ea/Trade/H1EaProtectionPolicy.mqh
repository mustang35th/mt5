//+------------------------------------------------------------------+
//|                                         H1EaProtectionPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_TRADE_H1EAPROTECTIONPOLICY_MQH
#define MSTNGH1EA_TRADE_H1EAPROTECTIONPOLICY_MQH

#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>

/**
 * 共通の保護判定を公開し、H1固有の決済理由を維持する互換クラス。
 */
class H1EaProtectionPolicy : public EaProtectionPolicy {
public:
    /**
     * broker理由とEA内部意図を分離した決済分類を返す。
     */
    static string closeReason(const string fromIntent, const string fromSource,
            const string fromBrokerReason) {
        return EaProtectionPolicy::closeReason("H1", fromIntent, fromSource, fromBrokerReason);
    }
};

#endif
