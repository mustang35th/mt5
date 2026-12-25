//+------------------------------------------------------------------+
//|                                            EaIndicatorPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_INDICATOR_POLICY_MQH
#define MSTNG_EA_INDICATOR_POLICY_MQH

#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotStrategyFactory.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotTimeFramePolicy.mqh>

/**
 * 統合EAのM5・M15・H1に通常版と同じ時間足別設定を適用し、矢印なしで判定する。
 */
class EaIndicatorPolicy {
public:
    /**
     * M5は専用の固定条件を使う。異なる時間足はFactoryで拒否する。
     */
    static ExpertAdvisorMTF_3in3 *create(MarketContext &fromContext) {
        return ZigZagElliotStrategyFactory::createM5(fromContext, false);
    }

    /**
     * 選択した時間足専用の判定だけを返す。従来判定への代替はしない。
     */
    static ExpertAdvisorMTF_3in3 *create(MarketContext &fromContext, const bool fromCorrection,
            const bool fromStrength) {
        ZigZagElliotConfig config;
        config.h1DirectionCorrectionEnabled = fromCorrection;
        config.m15H4MaxFibonacciExpansionPercent = 0.0;
        config.m15H1MaxFibonacciExpansionPercent = 0.0;
        config.currencyStrengthEnabled = fromStrength;
        config.currencyStrengthEntryFilterEnabled = fromStrength;
        ZigZagElliotTimeFramePolicy::apply(config, fromContext.timeFrame, false, false, fromStrength, 1);

        if (fromContext.timeFrame == PERIOD_M15) {
            return ZigZagElliotStrategyFactory::createM15(fromContext, config, false);
        }

        if (fromContext.timeFrame == PERIOD_H1) {
            return ZigZagElliotStrategyFactory::createH1(fromContext, config, false);
        }

        return NULL;
    }
};

#endif // MSTNG_EA_INDICATOR_POLICY_MQH
