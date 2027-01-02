//+------------------------------------------------------------------+
//|                                  Mtf3In3AlertRunInputBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_INPUT_BUILDER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_INPUT_BUILDER_MQH

#include <Mstng\Analysis\ElliotWaveStatisticsData.mqh>
#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版Runに保存する判定・DB設定を、既存の順序と書式で文字列へ変換する。
 * 設定の補正、実行モードの判定、Runの作成・保存・ハッシュ計算は行わない。
 */
class Mtf3In3AlertRunInputBuilder {
public:
    /**
     * 比較用の設定文字列を生成する。キー・順序・区切り・数値書式は保存仕様として維持する。
     *
     * @param fromConfig 呼出元で適用済みの設定。
     * @param fromTimeFrame 判定対象のチャート時間足。
     * @param fromEffectiveSaveStartTime 実行モードへ適用済みの保存開始日時。LIVEは0。
     * @return RunのinputTextとハッシュ計算に使用する文字列。
     */
    static string createInputText(const ZigZagElliotConfig &fromConfig,
            const ENUM_TIMEFRAMES fromTimeFrame, const datetime fromEffectiveSaveStartTime) {
        string inputText = "";
        appendCommonSettings(inputText, fromConfig);

        if (fromConfig.useIndicatorDirectionCorrection && fromConfig.higherAddedPointLimit != ZZE_ADDED_POINT_UNLIMITED) {
            inputText += "|higherAddedPointLimit=" + IntegerToString((int)fromConfig.higherAddedPointLimit);
        }

        if (fromTimeFrame == PERIOD_M1) {
            appendM1Settings(inputText, fromConfig);
        }

        if (fromTimeFrame == PERIOD_H1
                || fromTimeFrame == PERIOD_M15) {
            inputText += "|h1H4WaveRestrictionEnabled="
                + (string)fromConfig.h1H4WaveRestrictionEnabled;
        }

        if (fromTimeFrame == PERIOD_M5) {
            appendM5Settings(inputText, fromConfig);
        }

        appendH1Settings(inputText, fromConfig);
        if (fromTimeFrame == PERIOD_H1 && fromConfig.h1D1ToH1EntryPolicyEnabled) {
            appendH1IndicatorSettings(inputText, fromConfig);
        }

        if (fromTimeFrame == PERIOD_M15) {
            appendM15Settings(inputText, fromConfig);
        }

        appendStrengthSettings(inputText, fromConfig, fromTimeFrame);

        inputText += "|mtf3In3AlertTesterSaveStartTime="
            + Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                fromConfig.mtf3In3AlertTesterSaveStartTime
            );
        inputText += "|mtf3In3AlertEffectiveSaveStartTime="
            + Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                fromEffectiveSaveStartTime
            );

        inputText += "|" + PriceMovementAnalyzer::getCalculationProfileText();

        return inputText;
    }

    /**
     * すべての時間足のRunに残すH1の確認方式を追記する。
     */
    static void appendH1Settings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        inputText += "|h1W1ConfirmationMode="
            + getH1W1ConfirmationModeText(
                fromConfig.h1W1ConfirmationMode
            );
        inputText += "|h1DirectionAlignmentMode="
            + getH1DirectionAlignmentModeText(
                fromConfig.h1DirectionAlignmentMode
            );
        inputText += "|h1Ema200ConfirmationMode="
            + getH1Ema200ConfirmationModeText(
                fromConfig.h1Ema200ConfirmationMode
            );
    }

    /**
     * 通常版・全通貨版で共通の通貨強弱4項目を保存時の順に追記する。
     */
    static void appendStrengthSourceSettings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        inputText += "|currencyStrengthEnabled="
            + (string)fromConfig.currencyStrengthEnabled;
        inputText += "|currencyStrengthEntryFilterEnabled="
            + (string)fromConfig.currencyStrengthEntryFilterEnabled;
        inputText += "|currencyStrengthDatabaseProfile="
            + IntegerToString(
                (int)fromConfig.currencyStrengthDatabaseProfile
            );
        inputText += "|currencyStrengthVoteWeightMode="
            + IntegerToString(
                (int)fromConfig.currencyStrengthVoteWeightMode
            );
    }

private:
    /**
     * 値幅注意・表示波の回数制限・方向補正の共通設定を追記する。
     */
    static void appendCommonSettings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        inputText += "h1RangeWarningEnabled=" + (string)fromConfig.h1RangeWarningEnabled;
        inputText += "|h1RangeWarningJpyPips=" + DoubleToString(fromConfig.h1RangeWarningJpyPips, 8);
        inputText += "|h1RangeWarningMode=" + IntegerToString((int)fromConfig.h1RangeWarningMode);
        if (fromConfig.h1RangeWarningMode == H1_RANGE_WARNING_FIXED_JPY) {
            inputText += "|h1RangeWarningPolicy=H1_ADOPTED_WAVE_SAME_DIRECTION_JPY_ABS_PIPS_V1|";
        } else {
            inputText += "|h1RangeWarningPolicy=H1_ADOPTED_PARENT_135_NATIVE_PIPS_V2";
            inputText += "|h1RangeWarningStatisticsPeriod=" + ElliotWaveStatisticsData::getPeriodText() + "|";
        }
        inputText += "h1DisplayWaveEntryLimitEnabled="
            + (string)fromConfig.h1DisplayWaveEntryLimitEnabled;
        inputText += "|h1DirectionCorrectionEnabled="
            + (string)fromConfig.h1DirectionCorrectionEnabled;
    }

    /**
     * 対象の2足の主波条件と採用したD1方向の条件を続けて保存する。
     */
    static void appendWaveSettings(string &inputText, const string fromPrefix,
            const string fromHigher, const string fromCurrent) {
        inputText += "|" + fromPrefix + "MainWaveCondition=" + fromHigher + "_1_OR_3_OR_5_AND_" + fromCurrent + "_1_OR_3_OR_5";
        inputText += "|" + fromPrefix + "D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY";
    }

    /**
     * M5・M15共通のEMA200確認方式とH4必須設定を保存する。
     */
    static void appendEma200Settings(string &inputText, const string fromPrefix,
            const ZigZagElliotEntryPolicy &fromPolicy) {
        inputText += "|" + fromPrefix + "Ema200ConfirmationMode=" + getEma200Policy(fromPolicy.requireH4Ema200);
        inputText += "|" + fromPrefix + "H4Ema200FilterEnabled=" + (string)fromPolicy.requireH4Ema200;
    }

    /**
     * 長中期・中短期ともに方向一致だけを求める設定を保存する。
     */
    static void appendDirectionalStrengthSettings(string &inputText, const string fromPrefix) {
        inputText += "|" + fromPrefix + "LongMediumStrengthCondition=DIRECTION_ONLY";
        inputText += "|" + fromPrefix + "MediumShortStrengthCondition=DIRECTION_ONLY";
        inputText += "|" + fromPrefix + "CurrencyStrengthMinimumRankDifference=1";
        inputText += "|" + fromPrefix + "StrengthGapDirectionRequired=false";
    }

    /**
     * M1専用の波動・EMA200・値幅制限・順位差設定を追記する。
     */
    static void appendM1Settings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        ZigZagElliotEntryPolicy policy;
        policy.loadM1();
        appendWaveSettings(inputText, "m1", "M5", "M1");
        string ema200Policy = getEma200Policy(policy.requireH4Ema200);
        inputText += "|m1Ema200DirectionPolicy=" + ema200Policy;
        inputText += "|m1Ema200SignalPolicy=" + ema200Policy;
        inputText += "|m1H4Ema200FilterEnabled=" + (string)policy.requireH4Ema200;
        inputText += "|m1Ema200DistancePolicy=NONE";
        inputText += "|m1CurrencyStrengthCondition=MEDIUM_SHORT_DIRECTION_ONLY";
        inputText += "|m1GmmaCondition=M1_TREND_CROSS_2";
        inputText += "|m1M5GmmaRequired=false";
        inputText += getRangeFilterText("m1", policy.limitH1Range, policy.rangeMode);
        inputText += "|m1CurrencyStrengthGapDirectionMode="
            + IntegerToString((int)fromConfig.m1CurrencyStrengthGapDirectionMode);
        if (fromConfig.isLongMediumGapDirectionEnabled(PERIOD_M1)) {
            inputText += "|m1LongMediumPullback=MIN_GAP_4_LAST_ADVERSE_CHANGE_1";
        }

        inputText += "|m1DirectionCorrectionEnabled="
            + (string)fromConfig.m1DirectionCorrectionEnabled;
        if (fromConfig.m1DirectionCorrectionEnabled) {
            if (fromConfig.useIndicatorDirectionCorrection) {
                inputText += "|m1DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_MAX2_H4_H1_EMA200_WITH_M5_REQUIRED";
            } else {
                inputText += "|m1DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_ONE_WITH_M5_REQUIRED";
            }
        }
    }

    /**
     * M5の適用ポリシーと通常版固有の判定条件を追記する。
     */
    static void appendM5Settings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        inputText += "|m5Mn1AndW1Ema200Required="
            + (string)fromConfig.m5Mn1AndW1Ema200Required;
        inputText += "|m5D1ToM5EntryPolicyEnabled="
            + (string)fromConfig.m5D1ToM5EntryPolicyEnabled;
        if (fromConfig.m5D1ToM5EntryPolicyEnabled) {
            ZigZagElliotEntryPolicy policy;
            policy.loadM5();
            if (fromConfig.useIndicatorDirectionCorrection) {
                inputText += "|m5DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_MAX2_H4_H1_EMA200";
            } else {
                inputText += "|m5DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_ONE";
            }
            appendEma200Settings(inputText, "m5", policy);
            inputText += getRangeFilterText("m5", policy.limitH1Range, policy.rangeMode);
            inputText += "|m5Wave3FibonacciExpansionLimitEnabled=false";
            appendWaveSettings(inputText, "m5", "M15", "M5");
            appendDirectionalStrengthSettings(inputText, "m5");
        }
    }

    /**
     * 通常版H1の初回判定と、売買を制限しないH4注意を従来条件と区別して保存する。
     */
    static void appendH1IndicatorSettings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        ZigZagElliotEntryPolicy policy;
        policy.loadH1();
        inputText += "|h1D1ToH1EntryPolicyEnabled=true";
        if (fromConfig.h1DirectionCorrectionEnabled) {
            if (fromConfig.useIndicatorDirectionCorrection) {
                inputText += "|h1DirectionCorrectionCondition=D1_OR_H4_MAX2_H4_H1_EMA200";
            } else {
                inputText += "|h1DirectionCorrectionCondition=D1_OR_H4_ONE";
            }
        }

        inputText += "|h1MainWaveCondition=H1_1_OR_3_OR_5";
        inputText += "|h1D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY";
        inputText += "|h1ZigZagCondition=NOT_ADDED_BEFORE_COUNT";
        inputText += "|h1GmmaCondition=H1_TREND_CROSS_2";
        inputText += "|h1LongMediumStrengthCondition=DIRECTION_ONLY";
        inputText += "|h1MediumShortStrengthCondition=NOT_REQUIRED";
        inputText += getRangeFilterText("h1", policy.limitH1Range, policy.rangeMode);
        inputText += "|h1H4RangeWarning=EXCLUDE_P50_REFERENCE_ONLY";
        inputText += "|h1H4SubwaveWarning=ABOVE_V_REFERENCE_ONLY";
    }

    /**
     * M15専用のFE・EMA200距離・通貨強弱条件を追記する。
     */
    static void appendM15Settings(string &inputText, const ZigZagElliotConfig &fromConfig) {
        inputText += "|m15H4MaxFibonacciExpansionPercent="
            + DoubleToString(fromConfig.m15H4MaxFibonacciExpansionPercent, 1);
        inputText += "|m15H1MaxFibonacciExpansionPercent="
            + DoubleToString(fromConfig.m15H1MaxFibonacciExpansionPercent, 1);
        inputText += "|m15CurrencyEma200DistanceEnabled="
            + (string)fromConfig.m15CurrencyEma200DistanceEnabled;
        if (fromConfig.m15CurrencyEma200DistanceEnabled) {
            inputText += "|m15Ema200DistancePolicy=QUOTE_JPY_50_OTHER_25_PIPS_BEFORE_COUNT";
        }
        inputText += "|m15LongMediumCurrencyStrengthEnabled="
            + (string)fromConfig.m15LongMediumCurrencyStrengthEnabled;
        if (fromConfig.m15D1ToM15EntryPolicyEnabled) {
            ZigZagElliotEntryPolicy policy;
            policy.loadM15();
            inputText += "|m15D1ToM15EntryPolicyEnabled=true";
            if (fromConfig.h1DirectionCorrectionEnabled) {
                if (fromConfig.useIndicatorDirectionCorrection) {
                    inputText += "|m15DirectionCorrectionCondition=D1_OR_H4_OR_H1_MAX2_H4_H1_EMA200";
                } else {
                    inputText += "|m15DirectionCorrectionCondition=D1_OR_H4_OR_H1_ONE";
                }
            }

            appendWaveSettings(inputText, "m15", "H1", "M15");
            appendEma200Settings(inputText, "m15", policy);
            inputText += "|m15GmmaCondition=M15_TREND_CROSS_2";
            appendDirectionalStrengthSettings(inputText, "m15");
            inputText += getRangeFilterText("m15", policy.limitH1Range, policy.rangeMode);
        } else if (fromConfig.m15LongMediumCurrencyStrengthEnabled) {
            inputText += "|m15LongMediumStrengthCondition=RANK_DIFFERENCE_OR_DIRECTIONAL_EXTREME";
            inputText += "|m15CurrencyStrengthMinimumRankDifference=2";
            inputText += "|m15MediumShortStrengthCondition=NOT_REQUIRED";
            inputText += "|m15StrengthExtremeRankException=true";
        }
    }

    /**
     * 対象時間足の順位差条件と通貨強弱DB設定を追記する。
     */
    static void appendStrengthSettings(string &inputText, const ZigZagElliotConfig &fromConfig,
            const ENUM_TIMEFRAMES fromTimeFrame) {
        if (fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame)) {
            inputText += "|longMediumGapDirectionEnabled=true";
            inputText += "|longMediumGapCompareSeconds=300";
            inputText += "|longMediumGapCarryRule=LAST_NON_ZERO_CHANGE";
            inputText += "|longMediumGapMissingRule=RESET_UNKNOWN";
            inputText += "|longMediumGapLookbackDays=30";
        }

        if (fromConfig.isMediumShortGapDirectionEnabled(fromTimeFrame)) {
            inputText += "|mediumShortGapDirectionEnabled=true";
            inputText += "|mediumShortGapCompareSeconds=300";
            inputText += "|mediumShortGapCarryRule=LAST_NON_ZERO_CHANGE";
            inputText += "|mediumShortGapMissingRule=RESET_UNKNOWN";
            inputText += "|mediumShortGapLookbackDays=30";
        }

        appendStrengthSourceSettings(inputText, fromConfig);
    }

    /**
     * H4確認の設定に対応するシグナル成立条件を返す。
     */
    static string getEma200Policy(const bool fromRequireH4) {
        if (fromRequireH4) {
            return "H1_H4";
        }

        return "H1_ONLY";
    }

    /**
     * 表示用の注意設定とは独立したH1親波のENTRY制限をRunへ記録する。
     */
    static string getRangeFilterText(const string fromPrefix, const bool fromEnabled, const H1RangeWarningMode fromMode) {
        string text = "|" + fromPrefix + "H1RangeFilterEnabled=" + (string)fromEnabled;
        text += "|" + fromPrefix + "H1RangeFilterMode=" + EnumToString(fromMode);
        text += "|" + fromPrefix + "H1RangeFilterPolicy=ADOPTED_PARENT_135_SAME_DIRECTION_NATIVE_GTE_UNKNOWN_ALLOW";
        text += "|" + fromPrefix + "H1RangeFilterStatisticsPeriod=" + ElliotWaveStatisticsData::getPeriodText();

        return text;
    }
};

#endif
