//+------------------------------------------------------------------+
//|                                       Mtf3In3StrategyVersion.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_STRATEGY_VERSION_MQH
#define MSTNG_INDICATOR_MTF3_IN3_STRATEGY_VERSION_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版アラートRunの戦略バージョンを判定時間足と設定から決定する。
 * 同時に成立する条件は従来の上書き順で適用し、最後に順位差条件の識別子を付ける。
 */
class Mtf3In3StrategyVersion {
public:
    /**
     * 既存のRunと照合できる戦略バージョンを返す。
     */
    static string resolve(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        string strategyVersion = "MTF3IN3_V6";
        if (fromTimeFrame == PERIOD_M1) {
            strategyVersion = resolveM1Version(fromConfig);
        } else if (fromTimeFrame == PERIOD_M5) {
            strategyVersion = resolveM5Version(fromConfig);
        } else if (fromTimeFrame == PERIOD_M15) {
            strategyVersion = resolveM15Version(fromConfig);
        } else if (fromTimeFrame == PERIOD_H1) {
            strategyVersion = resolveH1Version(fromConfig, strategyVersion);
        }

        if (fromConfig.useIndicatorDirectionCorrection) {
            strategyVersion += "_EMA200_MAX2";
        }

        return strategyVersion + resolveGapSuffix(fromConfig, fromTimeFrame);
    }

private:
    /**
     * M1では方向補正の有効時だけ補正識別子を加える。
     */
    static string resolveM1Version(const ZigZagElliotConfig &fromConfig) {
        string strategyVersion = "MTF3IN3_M1_D1_WAVE_H1_EMA_GMMA_M1_ONLY_H4_EMA_SIGNAL_H1_RANGE_V46";
        if (fromConfig.m1DirectionCorrectionEnabled) {
            strategyVersion += "_CORRECTED";
        }

        return strategyVersion;
    }

    /**
     * M5の現行条件は従来のMN1・W1条件より後に適用する。
     */
    static string resolveM5Version(const ZigZagElliotConfig &fromConfig) {
        string strategyVersion = "MTF3IN3_M5_SPREAD5_V13";
        if (fromConfig.m5Mn1AndW1Ema200Required) {
            strategyVersion = "MTF3IN3_M5_MN1_W1_AND_V21";
        }
        if (fromConfig.m5D1ToM5EntryPolicyEnabled) {
            strategyVersion = "MTF3IN3_M5_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V47";
        }

        return strategyVersion;
    }

    /**
     * M15の従来条件を順に適用し、現行のD1～M15条件を最優先にする。
     */
    static string resolveM15Version(const ZigZagElliotConfig &fromConfig) {
        string strategyVersion = "MTF3IN3_M15_HIGHER_FE_V18";
        if (!fromConfig.h1H4WaveRestrictionEnabled) {
            strategyVersion = "MTF3IN3_M15_H4_WAVE_UNRESTRICTED_V20";
        }
        if (fromConfig.m15CurrencyEma200DistanceEnabled) {
            strategyVersion = "MTF3IN3_M15_CURRENCY_EMA_DISTANCE_V25";
        }
        if (fromConfig.m15LongMediumCurrencyStrengthEnabled) {
            strategyVersion = "MTF3IN3_M15_LONG_MEDIUM_EXTREME_OR_V30";
        }

        if (fromConfig.m15D1ToM15EntryPolicyEnabled) {
            strategyVersion = "MTF3IN3_M15_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V48";
        }

        return strategyVersion;
    }

    /**
     * H1ではH4波動制限の解除を方向補正より優先する。
     */
    static string resolveH1Version(const ZigZagElliotConfig &fromConfig, const string fromDefault) {
        if (fromConfig.h1D1ToH1EntryPolicyEnabled) {
            return "MTF3IN3_H1_D1_WAVE_EMA_H4_H1_H1_RANGE_WAVES135_V53";
        }

        if (!fromConfig.h1H4WaveRestrictionEnabled) {
            return "MTF3IN3_H1_H4_WAVE_UNRESTRICTED_V19";
        }

        if (fromConfig.h1DirectionCorrectionEnabled) {
            return "MTF3IN3_H1_CORRECTED_WAVES_V14";
        }

        return fromDefault;
    }

    /**
     * 時間足別の識別子の末尾に付ける順位差条件を返す。
     */
    static string resolveGapSuffix(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        if (fromTimeFrame == PERIOD_M1
                && fromConfig.isMediumShortGapDirectionEnabled(fromTimeFrame)) {
            if (fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame)) {
                return "_BOTH_GAP_LM_PULLBACK";
            }

            return "_MS_GAP_CARRY";
        }

        if (fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame)) {
            return "_LM_GAP_CARRY_V31";
        }

        return "";
    }
};

#endif
