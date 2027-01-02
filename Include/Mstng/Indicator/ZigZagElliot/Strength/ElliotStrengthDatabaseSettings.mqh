//+------------------------------------------------------------------+
//|                               ElliotStrengthDatabaseSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STRENGTH_DATABASE_SETTINGS_MQH
#define MSTNG_ELLIOT_STRENGTH_DATABASE_SETTINGS_MQH

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>

/** 通常版・Monitor・EAの通貨強弱再取得間隔（秒）。 */
const int ZZE_STRENGTH_REFRESH_SECONDS = 15;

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
     * 通常版・Monitorの固定条件と選択した参照元を反映する。
     */
    template<typename Settings>
    static void applyIndicator(Settings &fromTarget, const CurrencyStrengthRankDatabaseProfile fromProfile) {
        apply(fromTarget, CURRENCY_STRENGTH_DATABASE_FILE, CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR,
            ZZE_STRENGTH_USE_COMMON, fromProfile, ZZE_STRENGTH_VOTE_MODE);
    }

    /**
     * EAの時間足別設定に選択済みのDB設定だけを転記する。
     */
    template<typename Target, typename Source>
    static void copyDatabase(Target &fromTarget, const Source &fromSource) {
        apply(fromTarget, fromSource.currencyStrengthDatabaseFileName, fromSource.currencyStrengthDatabaseSplitByYear,
            fromSource.currencyStrengthDatabaseUseCommonFolder, fromSource.currencyStrengthDatabaseProfile,
            fromSource.currencyStrengthVoteWeightMode);
    }

    /**
     * インジケーターまたはEAに同じ5項目を反映する。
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
