//+------------------------------------------------------------------+
//|                               ElliotStrengthDatabaseSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STRENGTH_DATABASE_SETTINGS_MQH
#define MSTNG_ELLIOT_STRENGTH_DATABASE_SETTINGS_MQH

#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>

/** 通常版とMonitorの通貨強弱DBは端末共通領域に固定する。 */
const bool ZZE_STRENGTH_USE_COMMON = true;

/** 両インジケーターで同じ加重順位を参照する。 */
const CurrencyStrengthVoteWeightMode ZZE_STRENGTH_VOTE_MODE = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

/**
 * 通常版・Monitor・EAに通貨強弱の参照元を転記する。判定の有効化は呼出元で決める。
 */
class ElliotStrengthDatabaseSettings {
public:
    /**
     * ZigZagElliotConfigまたはEaIndicatorSettingsへ同じ5項目を反映する。
     */
    template<typename Settings>
    static void apply(Settings &fromTarget, const string fromFileName, const bool fromSplitByYear,
            const bool fromUseCommonFolder, const CurrencyStrengthRankDatabaseProfile fromProfile,
            const CurrencyStrengthVoteWeightMode fromVoteWeightMode) {
        fromTarget.currencyStrengthDatabaseFileName = fromFileName;
        fromTarget.currencyStrengthDatabaseSplitByYear = fromSplitByYear;
        fromTarget.currencyStrengthDatabaseUseCommonFolder = fromUseCommonFolder;
        fromTarget.currencyStrengthDatabaseProfile = fromProfile;
        fromTarget.currencyStrengthVoteWeightMode = fromVoteWeightMode;
    }
};

#endif // MSTNG_ELLIOT_STRENGTH_DATABASE_SETTINGS_MQH
