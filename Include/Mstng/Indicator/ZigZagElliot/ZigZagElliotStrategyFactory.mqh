//+------------------------------------------------------------------+
//|                                  ZigZagElliotStrategyFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH
#define MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3Config.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3Factory.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M1Indicator.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M5Indicator.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3M5Policy.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版の設定を判定用に変換し、対象時間足に応じて専用判定と共通判定を選択する。
 */
class ZigZagElliotStrategyFactory {
public:
    /**
     * M1と通常条件のM5は専用判定を使い、それ以外は共通の生成処理に渡す。
     * @return 呼び出し元が解放する判定インスタンス。生成失敗時はNULL。
     */
    static ExpertAdvisorMTF_3in3 *create(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig) {
        ExpertAdvisorMtf3In3Config strategyConfig;
        strategyConfig.isDrawArrow = true;
        strategyConfig.h1W1ConfirmationMode = fromConfig.h1W1ConfirmationMode;
        strategyConfig.h1DirectionAlignmentMode = fromConfig.h1DirectionAlignmentMode;
        strategyConfig.h1Ema200ConfirmationMode = fromConfig.h1Ema200ConfirmationMode;
        strategyConfig.h1DirectionCorrectionEnabled = fromConfig.h1DirectionCorrectionEnabled;
        strategyConfig.m15H4MaxFibonacciExpansionPercent = fromConfig.m15H4MaxFibonacciExpansionPercent;
        strategyConfig.m15H1MaxFibonacciExpansionPercent = fromConfig.m15H1MaxFibonacciExpansionPercent;
        strategyConfig.h1Mn1AndW1Ema200Required = fromConfig.h1Mn1AndW1Ema200Required;
        strategyConfig.h1H4WaveRestrictionEnabled = fromConfig.h1H4WaveRestrictionEnabled;
        strategyConfig.m5Mn1AndW1Ema200Required = fromConfig.m5Mn1AndW1Ema200Required;
        strategyConfig.m5D1ToM5EntryPolicyEnabled = fromConfig.m5D1ToM5EntryPolicyEnabled;
        strategyConfig.m5CurrencyStrengthMinimumRankDifference = fromConfig.m5CurrencyStrengthMinimumRankDifference;
        strategyConfig.m15CurrencyEma200DistanceEnabled = fromConfig.m15CurrencyEma200DistanceEnabled;
        strategyConfig.m15LongMediumCurrencyStrengthEnabled = fromConfig.m15LongMediumCurrencyStrengthEnabled;
        strategyConfig.m1M5AndM1WavePolicyEnabled = fromMarketContext.timeFrame == PERIOD_M1;
        strategyConfig.m1DirectionCorrectionEnabled = fromConfig.m1DirectionCorrectionEnabled;

        if (fromMarketContext.timeFrame == PERIOD_M5 && fromConfig.m5D1ToM5EntryPolicyEnabled) {
            Mtf3In3M5Policy::apply(strategyConfig, true, fromConfig.m5CurrencyStrengthMinimumRankDifference);

            return new ExpertAdvisorMtf3In3M5Indicator(
                fromMarketContext, strategyConfig.isDrawArrow);
        }

        if (fromMarketContext.timeFrame == PERIOD_M1) {
            return new ExpertAdvisorMtf3In3M1Indicator(
                fromMarketContext, strategyConfig.isDrawArrow, strategyConfig.m1DirectionCorrectionEnabled, false);
        }

        return ExpertAdvisorMtf3In3Factory::create(fromMarketContext, strategyConfig);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH
