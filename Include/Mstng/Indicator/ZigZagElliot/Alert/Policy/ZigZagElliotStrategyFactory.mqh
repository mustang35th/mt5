//+------------------------------------------------------------------+
//|                                  ZigZagElliotStrategyFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH
#define MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Config.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3H1Indicator.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M15Indicator.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M1Indicator.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M5Indicator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版の時間足別判定を生成し、M1はMonitor、M5・M15・H1は統合EAと共有する。
 */
class ZigZagElliotStrategyFactory {
public:
    /**
     * M1と通常条件のM5・M15・H1は専用判定を使い、それ以外は共通の生成処理に渡す。
     * @return 呼び出し元が解放する判定インスタンス。生成失敗時はNULL。
     */
    static ExpertAdvisorMTF_3in3 *create(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig,
            const bool fromIsDrawArrow = true) {
        return ZigZagElliotStrategyFactory::createIndicator(fromMarketContext, fromConfig, fromIsDrawArrow);
    }

    /**
     * 通常版とMstngM5Eaで同じM5判定を生成する。EAでは矢印を描画しない。
     * @return 呼び出し元が解放する判定インスタンス。M5以外または生成失敗時はNULL。
     */
    static ExpertAdvisorMTF_3in3 *createM5(MarketContext &fromMarketContext, const bool fromIsDrawArrow) {
        if (fromMarketContext.timeFrame != PERIOD_M5) {
            return NULL;
        }

        return new ExpertAdvisorMtf3In3M5Indicator(fromMarketContext, fromIsDrawArrow);
    }

    /**
     * 通常版と統合EAのM15判定を生成する。別時間足への誤適用を防ぐ。
     */
    static ExpertAdvisorMTF_3in3 *createM15(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow) {
        if (fromMarketContext.timeFrame != PERIOD_M15) {
            return NULL;
        }

        return new ExpertAdvisorMtf3In3M15Indicator(fromMarketContext, fromConfig, fromIsDrawArrow);
    }

    /**
     * 通常版と統合EAのH1判定を生成する。別時間足への誤適用を防ぐ。
     */
    static ExpertAdvisorMTF_3in3 *createH1(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow) {
        if (fromMarketContext.timeFrame != PERIOD_H1) {
            return NULL;
        }

        return new ExpertAdvisorMtf3In3H1Indicator(fromMarketContext, fromConfig, fromIsDrawArrow);
    }

    /**
     * 通常版・Monitor共通のM1判定を生成する。GMMAはM1のみ確認する。
     * @param fromIsDrawArrow 通常版は矢印を描画し、Monitorは描画しない。
     * @return 呼び出し元が解放する判定インスタンス。M1以外または生成失敗時はNULL。
     */
    static ExpertAdvisorMTF_3in3 *createM1(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow) {
        if (fromMarketContext.timeFrame != PERIOD_M1) {
            return NULL;
        }

        return ZigZagElliotStrategyFactory::createIndicator(fromMarketContext, fromConfig, fromIsDrawArrow);
    }

    /**
     * 全通貨Listは既存の共通判定を矢印なしで生成し、専用判定へ切り替えない。
     */
    static ExpertAdvisorMTF_3in3 *createList(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig) {
        return ZigZagElliotStrategyFactory::createStandard(fromMarketContext, fromConfig, false, true);
    }

private:
    /**
     * 通常版・Monitor・統合EAの補正方式を生成時に揃える。単体EAの直接生成には適用しない。
     */
    static ExpertAdvisorMTF_3in3 *createIndicator(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow) {
        ExpertAdvisorMTF_3in3 *strategy = NULL;
        if (fromMarketContext.timeFrame == PERIOD_M1) {
            strategy = new ExpertAdvisorMtf3In3M1Indicator(
                fromMarketContext, fromIsDrawArrow, fromConfig.m1DirectionCorrectionEnabled, false);
        } else {
            strategy = ZigZagElliotStrategyFactory::createOtherTimeFrame(fromMarketContext, fromConfig, fromIsDrawArrow);
        }

        if (strategy != NULL && fromConfig.useIndicatorDirectionCorrection) {
            strategy.enableIndicatorDirectionCorrection();
            strategy.setHigherAddedPointLimit((int)fromConfig.higherAddedPointLimit);
        }

        return strategy;
    }

    /**
     * 通常版のM1以外の時間足に対応する判定を生成する。
     */
    static ExpertAdvisorMTF_3in3 *createOtherTimeFrame(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow) {
        if (fromMarketContext.timeFrame == PERIOD_M5 && fromConfig.m5D1ToM5EntryPolicyEnabled) {
            return ZigZagElliotStrategyFactory::createM5(fromMarketContext, fromIsDrawArrow);
        }

        if (fromMarketContext.timeFrame == PERIOD_M15 && fromConfig.m15D1ToM15EntryPolicyEnabled) {
            return ZigZagElliotStrategyFactory::createM15(fromMarketContext, fromConfig, fromIsDrawArrow);
        }

        if (fromMarketContext.timeFrame == PERIOD_H1 && fromConfig.h1D1ToH1EntryPolicyEnabled) {
            return ZigZagElliotStrategyFactory::createH1(fromMarketContext, fromConfig, fromIsDrawArrow);
        }

        return ZigZagElliotStrategyFactory::createStandard(fromMarketContext, fromConfig, fromIsDrawArrow, false);
    }

    /**
     * 共通の確認条件を転記する。Listは残りの項目に従来の初期値を使う。
     */
    static ExpertAdvisorMTF_3in3 *createStandard(MarketContext &fromMarketContext,
            const ZigZagElliotConfig &fromConfig, const bool fromIsDrawArrow, const bool fromList) {
        ExpertAdvisorMtf3In3Config strategyConfig;
        strategyConfig.isDrawArrow = fromIsDrawArrow;
        strategyConfig.h1W1ConfirmationMode = fromConfig.h1W1ConfirmationMode;
        strategyConfig.h1DirectionAlignmentMode = fromConfig.h1DirectionAlignmentMode;
        strategyConfig.h1Ema200ConfirmationMode = fromConfig.h1Ema200ConfirmationMode;

        if (!fromList) {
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
        }

        return ExpertAdvisorMtf3In3Factory::create(fromMarketContext, strategyConfig);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_STRATEGY_FACTORY_MQH
