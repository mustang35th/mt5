//+------------------------------------------------------------------+
//|                                                   M5EaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_CONFIG_CONFIG_MQH
#define MSTNGM5EA_CONFIG_CONFIG_MQH

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * M5単一通貨EAへ渡す取引設定と通貨強弱の参照設定。
 */
struct M5EaSettings {
    /** 固定ロット。 */
    double lotSize;

    /** 許容する最大初期SL幅。 */
    double maxInitialStopLossPips;

    /** Testerだけで使用する売買開始日時。0は日時制限なし。 */
    datetime testerTradeStartTime;

    /** 初期SLのZigZag基準点からの余白。 */
    double initialStopLossBufferPips;

    /** トレイルSLの確定ZigZagからの余白。 */
    double trailStopLossBufferPips;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool currencyStrengthEnabled;

    /** 各期間で端順位とOR判定する順位差基準。 */
    int currencyStrengthMinimumRankDifference;

    /** 長中期順位差の直近増減方向を要求する場合true。 */
    bool longMediumGapDirectionEnabled;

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
     * 通常版M5と同じ通貨強弱条件、既存EAと同じSL余白で初期化する。
     */
    M5EaSettings() {
        this.lotSize = 0.01;
        this.maxInitialStopLossPips = 100.0;
        this.testerTradeStartTime = 0;
        this.initialStopLossBufferPips = 10.0;
        this.trailStopLossBufferPips = 10.0;
        this.currencyStrengthEnabled = true;
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        this.currencyStrengthMinimumRankDifference = 4;
        this.longMediumGapDirectionEnabled = true;
#else
        this.currencyStrengthMinimumRankDifference = 1;
        this.longMediumGapDirectionEnabled = false;
#endif
        this.currencyStrengthDatabaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;
        this.currencyStrengthDatabaseSplitByYear = true;
        this.currencyStrengthDatabaseUseCommonFolder = true;
        this.currencyStrengthDatabaseProfile = CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
        this.currencyStrengthVoteWeightMode = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
    }
};

/**
 * M5単一通貨EAの有効設定と、専用の保存・管理識別子を保持する。
 */
class M5EaConfig : public EaConfigInitializer {
public:
    /** 統合EAの新規判定のみ通常版と同じ最大2足補正を使う。 */
    bool useIndicatorDirectionCorrection;

    /** 初期SLのZigZag基準点からの余白。 */
    double initialStopLossBufferPips;

    /** トレイルSLの確定ZigZagからの余白。 */
    double trailStopLossBufferPips;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool currencyStrengthEnabled;

    /** 各期間で端順位とOR判定する順位差基準。 */
    int currencyStrengthMinimumRankDifference;

    /** 長中期順位差の直近増減方向を要求する場合true。 */
    bool longMediumGapDirectionEnabled;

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
     * 保存先・口座情報を未取得にし、入力の初期値を保持する。
     */
    M5EaConfig() {
        this.useIndicatorDirectionCorrection = false;
        M5EaSettings settings;
        this.copySettings(settings);
        this.resetRuntime("mstng-m5-ea.sqlite");
    }

    /**
     * 設定・口座・価格単位を検証し、M5専用の保存識別子を生成する。
     *
     * @param fromSymbol 対象シンボル。
     * @param fromSettings EAの入力設定。
     * @return M5チャートと取引設定が有効な場合true。
     */
    bool initialize(const string fromSymbol, const M5EaSettings &fromSettings) {
        this.lastError = "";
        this.symbolName = fromSymbol;
        this.copySettings(fromSettings);
        this.lotSize = NormalizeDouble(fromSettings.lotSize, 8);

        if (!this.initializeRuntime(PERIOD_M5, "mstng-m5-ea", fromSettings.testerTradeStartTime)) {
            return false;
        }

        if (!M5EaConfig::isPipsSettingValid(this.initialStopLossBufferPips)
                || !M5EaConfig::isPipsSettingValid(this.trailStopLossBufferPips)) {
            return this.fail("INVALID_SL_BUFFER_PIPS");
        }

        if (this.currencyStrengthMinimumRankDifference < 1
                || this.currencyStrengthMinimumRankDifference > 7) {
            return this.fail("INVALID_CURRENCY_STRENGTH_RANK_DIFFERENCE");
        }

        if (this.currencyStrengthDatabaseProfile < CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_TESTER
                || this.currencyStrengthDatabaseProfile > CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER
                || this.currencyStrengthVoteWeightMode < CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM
                || this.currencyStrengthVoteWeightMode > CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED
                || (this.currencyStrengthEnabled && StringLen(this.currencyStrengthDatabaseFileName) == 0)) {
            return this.fail("INVALID_CURRENCY_STRENGTH_SOURCE");
        }

        return this.initializeMarket(PERIOD_M5, 14);
    }

    /**
     * 実際のM5判定と取引・参照設定を保存用文字列へ固定する。
     */
    string createCanonicalText() const {
        int minimumRankDifference = 1;
        bool gapDirectionEnabled = false;
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        minimumRankDifference = this.currencyStrengthMinimumRankDifference;
        gapDirectionEnabled = this.longMediumGapDirectionEnabled;
#endif
        string text = "M5_EA_CONFIG_V1|LOT_SIZE=" + DoubleToString(this.lotSize, 8)
            + "|MAX_INITIAL_SL_PIPS=" + DoubleToString(this.maxInitialStopLossPips, 1)
            + "|INITIAL_SL_BUFFER_PIPS=" + DoubleToString(this.initialStopLossBufferPips, 1)
            + "|TRAIL_SL_BUFFER_PIPS=" + DoubleToString(this.trailStopLossBufferPips, 1)
            + "|MAX_SPREAD_PIPS=5.0|ANALYSIS_START_TIME_FRAME=MN1"
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
            + "|DIRECTION_ALIGNMENT_MODE=D1_OPTIONAL_H4_H1_M15_ONE_CORRECTION"
            + "|EMA200_CONFIRMATION_MODE=H1_M15_M5_REQUIRED|EMA200_DISTANCE_REQUIRED=0"
            + "|MAIN_WAVE_CONDITION=M15_1_OR_3_AND_M5_1_OR_3|M5_WAVE3_MAX_FE_PERCENT=161.8"
#else
            + "|DIRECTION_ALIGNMENT_MODE=" + getAlignmentMode(this.useIndicatorDirectionCorrection)
            + "|D1_WAVE_DIRECTION_REQUIRED=1"
            + "|EMA200_CONFIRMATION_MODE=" + getEma200ConfirmationMode() + "|EMA200_DISTANCE_REQUIRED=0"
            + "|MAIN_WAVE_CONDITION=M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5|M5_WAVE3_MAX_FE_PERCENT=NONE"
            + "|H1_RANGE_FILTER_MODE=" + getH1RangeFilterMode()
#endif
            + "|GMMA_TIME_FRAME=M5|ZIGZAG_CONFIRMED_REQUIRED=1|H1_DISPLAY_WAVE_ENTRY_LIMIT_ENABLED=0"
            + "|CURRENCY_STRENGTH_ENTRY_FILTER_ENABLED=" + IntegerToString((int)this.currencyStrengthEnabled)
            + "|CURRENCY_STRENGTH_MINIMUM_RANK_DIFFERENCE=" + IntegerToString(minimumRankDifference)
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
            + "|CURRENCY_STRENGTH_RANK_CONDITION=BOTH_DIRECTION_AND_EACH_GAP_OR_END_RANK"
#else
            + "|CURRENCY_STRENGTH_RANK_CONDITION=BOTH_DIRECTION_ONLY"
#endif
            + "|LONG_MEDIUM_GAP_DIRECTION_ENABLED=" + IntegerToString((int)gapDirectionEnabled)
            + "|MEDIUM_SHORT_GAP_DIRECTION_ENABLED=0|ENTRY_COUNT=1"
            + "|CURRENCY_STRENGTH_DATABASE_PROFILE=" + IntegerToString((int)this.currencyStrengthDatabaseProfile)
            + "|CURRENCY_STRENGTH_VOTE_WEIGHT_MODE=" + IntegerToString((int)this.currencyStrengthVoteWeightMode)
            + "|CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR=" + IntegerToString((int)this.currencyStrengthDatabaseSplitByYear)
            + "|CURRENCY_STRENGTH_DATABASE_USE_COMMON_FOLDER=" + IntegerToString((int)this.currencyStrengthDatabaseUseCommonFolder)
            + "|CURRENCY_STRENGTH_REFRESH_SECONDS=15"
            + "|LIVE_FIRST_EVALUATION_SECONDS=1|LIVE_EVALUATION_INTERVAL_SECONDS=30"
            + "|TESTER_WARMUP_DEFER_DB_TIMER=1"
            + "|TESTER_EVALUATION_TRIGGER=TICK|TESTER_TRADE_START_TIME=" + IntegerToString(this.testerTradeStartTime);
        EaTextUtil::appendField(text, "CURRENCY_STRENGTH_DATABASE_FILE_NAME", this.currencyStrengthDatabaseFileName);

        return text;
    }

    /**
     * Runと判定記録に同じ補正方式を残す。
     */
    static string getAlignmentMode(const bool fromUseIndicator) {
        if (fromUseIndicator) {
            return "D1_H4_H1_M15_UP_TO_TWO_CORRECTIONS_H4_H1_EMA200";
        }

        return "D1_H4_H1_M15_ONE_CORRECTION";
    }

    /**
     * 0以上・小数1桁の有限なpips設定を許可する。
     */
    static bool isPipsSettingValid(const double fromPips) {
        return MathIsValidNumber(fromPips) && fromPips != EMPTY_VALUE && fromPips >= 0.0
            && MathAbs(NormalizeDouble(fromPips, 1) - fromPips) <= 0.00000001;
    }

    /**
     * M5単一通貨EAのプログラム世代を返す。
     */
    static string getProgramVersion() {
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        return "1.05";
#else
        return "1.06";
#endif
    }

    /**
     * 通常版と同じM5設定からRunと判定記録に残すEMA200対象足を取得する。
     */
    static string getEma200ConfirmationMode() {
        ZigZagElliotEntryPolicy policy;
        policy.loadM5();
        if (policy.requireH4Ema200) {
            return "H1_H4_REQUIRED";
        }

        return "H1_ONLY";
    }

    /**
     * H1親波の値幅制限が無効ならOFF、有効なら統計方式を返す。
     */
    static string getH1RangeFilterMode() {
        ZigZagElliotEntryPolicy policy;
        policy.loadM5();
        if (!policy.limitH1Range) {
            return "OFF";
        }

        H1RangeWarning warning;
        warning.mode = policy.rangeMode;

        return warning.modeText();
    }

    /**
     * 通常版M5判定・通貨強弱・確定ZigZag SLを含む戦略世代を返す。
     */
    static string getStrategyVersion() {
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        return "M5_ZIGZAG_ELLIOT_STRENGTH_ZIGZAG_SL_D1_OPTIONAL_TEST_V1";
#else
        return "M5_ZIGZAG_ELLIOT_SHARED_ENTRY_ZIGZAG_SL_V6";
#endif
    }

private:
    /**
     * 入力設定を保持する。Tester開始時刻はinitializeで実行環境に従い適用する。
     */
    void copySettings(const M5EaSettings &fromSettings) {
        this.lotSize = fromSettings.lotSize;
        this.maxInitialStopLossPips = fromSettings.maxInitialStopLossPips;
        this.initialStopLossBufferPips = fromSettings.initialStopLossBufferPips;
        this.trailStopLossBufferPips = fromSettings.trailStopLossBufferPips;
        this.currencyStrengthEnabled = fromSettings.currencyStrengthEnabled;
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        this.currencyStrengthMinimumRankDifference = fromSettings.currencyStrengthMinimumRankDifference;
        this.longMediumGapDirectionEnabled = fromSettings.longMediumGapDirectionEnabled;
#else
        this.currencyStrengthMinimumRankDifference = 1;
        this.longMediumGapDirectionEnabled = false;
#endif
        this.currencyStrengthDatabaseFileName = fromSettings.currencyStrengthDatabaseFileName;
        this.currencyStrengthDatabaseSplitByYear = fromSettings.currencyStrengthDatabaseSplitByYear;
        this.currencyStrengthDatabaseUseCommonFolder = fromSettings.currencyStrengthDatabaseUseCommonFolder;
        this.currencyStrengthDatabaseProfile = fromSettings.currencyStrengthDatabaseProfile;
        this.currencyStrengthVoteWeightMode = fromSettings.currencyStrengthVoteWeightMode;
    }
};

#endif
