//+------------------------------------------------------------------+
//|                                          EaIndicatorSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_INDICATOR_SETTINGS_MQH
#define MSTNG_EA_INDICATOR_SETTINGS_MQH

#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>

/**
 * 統合EAの通常版判定設定。単体EAからは明示的に有効化されない限り使用しない。
 */
struct EaIndicatorSettings {
    /** 通常版ZigZagElliotの判定を選択する場合true。 */
    bool enabled;

    /** M15・H1の上位足最大2足補正。 */
    bool directionCorrectionEnabled;

    /** 順位差の増減は統合EAの判定対象外。 */
    bool longMediumGapDirectionEnabled;

    /** 通貨強弱をエントリー条件に使用する場合true。 */
    bool currencyStrengthEnabled;

    /** 通貨強弱順位を参照するDB名。 */
    string currencyStrengthDatabaseFileName;

    /** 年別の通貨強弱DBを参照する場合true。 */
    bool currencyStrengthDatabaseSplitByYear;

    /** 通貨強弱DBをCommonから読む場合true。 */
    bool currencyStrengthDatabaseUseCommonFolder;

    /** 通貨強弱のLIVE・TESTER参照元。 */
    CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile;

    /** 通貨強弱の票重み付け方式。 */
    CurrencyStrengthVoteWeightMode currencyStrengthVoteWeightMode;

    /**
     * 単体版の従来判定と保護専用の動作を初期値にする。
     */
    EaIndicatorSettings() {
        this.enabled = false;
        this.directionCorrectionEnabled = true;
        this.longMediumGapDirectionEnabled = false;
        this.currencyStrengthEnabled = false;
        this.currencyStrengthDatabaseFileName = "";
        this.currencyStrengthDatabaseSplitByYear = true;
        this.currencyStrengthDatabaseUseCommonFolder = true;
        this.currencyStrengthDatabaseProfile = CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
        this.currencyStrengthVoteWeightMode = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
    }

    /**
     * 通貨強弱の取得元が設定されているか確認する。
     */
    bool isValid() const {
        if (!this.enabled || !this.currencyStrengthEnabled) {
            return true;
        }

        return this.currencyStrengthDatabaseProfile >= CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_TESTER
            && this.currencyStrengthDatabaseProfile <= CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER
            && this.currencyStrengthVoteWeightMode >= CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM
            && this.currencyStrengthVoteWeightMode <= CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED
            && StringLen(this.currencyStrengthDatabaseFileName) > 0;
    }

    /**
     * 統合EAの判定条件をRunの設定およびハッシュに含める。
     */
    string entryText(const ENUM_TIMEFRAMES fromPeriod) const {
        ZigZagElliotEntryPolicy policy;
        policy.load(fromPeriod);
        string rangeMode = "OFF";
        if (policy.limitH1Range) {
            H1RangeWarning warning;
            warning.mode = policy.rangeMode;
            rangeMode = warning.modeText();
        }

        string emaMode = "H1_ONLY";
        if (policy.requireH4Ema200) {
            emaMode = "H1_H4_REQUIRED";
        }

        string frames = "D1_TO_M15|ENTRY_WAVE_FRAMES=H1_M15|GMMA_TIME_FRAME=M15";
        string strength = "BOTH_DIRECTION_ONLY";
        if (fromPeriod == PERIOD_H1) {
            frames = "D1_TO_H1|ENTRY_WAVE_FRAMES=H1|GMMA_TIME_FRAME=H1";
            strength = "LONG_MEDIUM_DIRECTION_ONLY";
        }

        return "|ENTRY_POLICY=ZIGZAG_ELLIOT_V2|CORRECTION_POLICY=UP_TO_TWO_H4_H1_EMA200|DIRECTION_ALIGNMENT_MODE=" + frames
            + "|ENTRY_WAVES=1,3,5|D1_WAVE_DIRECTION_REQUIRED=1|ZIGZAG_CONFIRMED_REQUIRED=1"
            + "|EMA200_CONFIRMATION_MODE=" + emaMode + "|H1_RANGE_FILTER_MODE=" + rangeMode
            + "|DIRECTION_CORRECTION_ENABLED=" + IntegerToString((int)this.directionCorrectionEnabled)
            + "|CURRENCY_STRENGTH_ENTRY_FILTER_ENABLED=" + IntegerToString((int)this.currencyStrengthEnabled)
            + "|STRENGTH_CONDITION=" + strength
            + "|STRENGTH_PROFILE=" + EnumToString(this.currencyStrengthDatabaseProfile)
            + "|STRENGTH_WEIGHT=" + EnumToString(this.currencyStrengthVoteWeightMode)
            + "|STRENGTH_SPLIT=" + IntegerToString((int)this.currencyStrengthDatabaseSplitByYear)
            + "|STRENGTH_COMMON=" + IntegerToString((int)this.currencyStrengthDatabaseUseCommonFolder)
            + "|STRENGTH_DB=" + this.currencyStrengthDatabaseFileName;
    }
};

#endif // MSTNG_EA_INDICATOR_SETTINGS_MQH
