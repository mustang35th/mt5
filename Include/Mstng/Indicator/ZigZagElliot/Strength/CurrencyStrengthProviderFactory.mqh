//+------------------------------------------------------------------+
//|                              CurrencyStrengthProviderFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PROVIDER_FACTORY_MQH
#define MSTNG_CURRENCY_STRENGTH_PROVIDER_FACTORY_MQH

#include <Mstng\Database\Service\CurrencyStrengthExecutionInfoProvider.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionProvider.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankQueryMode.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版・Monitor・EAの順位取得先を生成する。生成した取得先は呼出元が解放する。
 */
class CurrencyStrengthProviderFactory {
public:
    /**
     * 順位の検索方式と通貨単位の共有を、各呼出元の用途に合わせる。
     */
    static CurrencyStrengthExecutionInfoProvider *createExecution(const CurrencyStrengthReadSettings &fromSettings,
            const CurrencyStrengthRankQueryMode fromMode, const bool fromShareRanks) {
        return new CurrencyStrengthExecutionInfoProvider(
            fromSettings.databaseFileName, fromSettings.databaseSplitByYear, fromSettings.databaseUseCommonFolder,
            fromSettings.databaseProfile, fromMode, fromSettings.refreshSeconds,
            fromSettings.voteWeightMode, fromShareRanks);
    }

    /**
     * 対象ペアの順位差履歴を取得する。直近データを優先するかは呼出元が指定する。
     */
    static CurrencyStrengthRankGapDirectionProvider *createGap(const CurrencyStrengthReadSettings &fromSettings,
            const CurrencyStrengthPairInfo &fromPair, const bool fromRecentFirst) {
        return new CurrencyStrengthRankGapDirectionProvider(
            fromSettings.databaseFileName, fromSettings.databaseSplitByYear, fromSettings.databaseUseCommonFolder,
            fromSettings.databaseProfile, fromSettings.voteWeightMode, Util::isStrategyTester(),
            fromPair.baseCurrency, fromPair.quoteCurrency, fromSettings.refreshSeconds, fromRecentFirst);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PROVIDER_FACTORY_MQH
