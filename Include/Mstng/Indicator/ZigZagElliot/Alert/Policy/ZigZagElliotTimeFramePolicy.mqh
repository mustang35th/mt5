//+------------------------------------------------------------------+
//|                                  ZigZagElliotTimeFramePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TIME_FRAME_POLICY_MQH
#define MSTNG_ZIGZAG_ELLIOT_TIME_FRAME_POLICY_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/** 通常版とMonitorでは判定足の直上からD1まで、最新点が追加点の時間足を1足まで許容する。 */
const ZigZagElliotAddedPointLimit indicatorHigherAddedPointLimit = ZZE_ADDED_POINT_ONE;

/** 通常版とMonitorの共通判定条件。 */
#define ZZE_DEFAULT_M1_CORRECTION true
#define ZZE_DEFAULT_H1_WAVE_LIMIT false
#define ZZE_DEFAULT_M1_STRENGTH_FILTER true
#define ZZE_DEFAULT_M5_STRENGTH_FILTER true
const int ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE = 1;

/**
 * 通常版とMonitorのチャート時間足に応じて、波動・EMA200・通貨強弱の設定を適用する。
 * 統合EAはM5・M15・H1で時間足別の処理を共有し、個別設定を維持する。
 */
class ZigZagElliotTimeFramePolicy {
public:
    /**
     * 通常版とMonitorに同一の判定条件を適用する。表示・通知・保存は呼出側で設定する。
     */
    static void applyIndicator(ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        // H1の方向補正と通貨強弱を有効にする。順位フィルターはH1以外を下のapplyで設定する。
        applyEntryInputs(fromConfig, fromTimeFrame, true, true, fromTimeFrame == PERIOD_H1);
        fromConfig.higherAddedPointLimit = indicatorHigherAddedPointLimit;
        fromConfig.m1DirectionCorrectionEnabled = ZZE_DEFAULT_M1_CORRECTION;
        fromConfig.h1DisplayWaveEntryLimitEnabled = ZZE_DEFAULT_H1_WAVE_LIMIT;
        fromConfig.m5LongMediumGapDirectionEnabled = false;
        fromConfig.m15LongMediumGapDirectionEnabled = false;
        fromConfig.m1CurrencyStrengthGapDirectionMode = M1_CURRENCY_STRENGTH_GAP_OFF;

        apply(fromConfig, fromTimeFrame, ZZE_DEFAULT_M1_STRENGTH_FILTER,
            ZZE_DEFAULT_M5_STRENGTH_FILTER, true, ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE);
    }

    /**
     * 通常版と統合EAで、時間足別のフィルター適用前に共通入力を設定する。
     * M15はH4・H1のFE上限を設けない。
     */
    static void applyEntryInputs(ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const bool fromH1Correction, const bool fromStrength, const bool fromFilter) {
        fromConfig.useIndicatorDirectionCorrection = fromTimeFrame == PERIOD_H1 || fromTimeFrame == PERIOD_M15
            || fromTimeFrame == PERIOD_M5 || fromTimeFrame == PERIOD_M1;
        fromConfig.h1DirectionCorrectionEnabled = fromH1Correction;
        fromConfig.m15H4MaxFibonacciExpansionPercent = 0.0;
        fromConfig.m15H1MaxFibonacciExpansionPercent = getM15H1MaxFibonacciExpansionPercent();
        fromConfig.currencyStrengthEnabled = fromStrength;
        fromConfig.currencyStrengthEntryFilterEnabled = fromFilter;
    }

    /**
     * 設定前の入力検証にも同じH1のFE上限を渡す。
     */
    static double getM15H1MaxFibonacciExpansionPercent() {
        return 0.0;
    }

    /**
     * 共通入力を設定した直後の新しい設定に、時間足固有の条件を反映する。
     * H1の通貨強弱は呼び出し元で指定した長中期の設定を維持する。
     */
    static void apply(ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const bool fromM1Filter, const bool fromM5Filter, const bool fromM15Filter,
            const int fromM5MinimumRankDifference) {
        applyWaveSettings(fromConfig, fromTimeFrame);
        fromConfig.applyH1EntryPolicy();

        fromConfig.m15CurrencyEma200DistanceEnabled = false;
        if (fromConfig.h1D1ToH1EntryPolicyEnabled || fromConfig.m15D1ToM15EntryPolicyEnabled) {
            fromConfig.h1W1ConfirmationMode = H1_W1_CONFIRMATION_OFF;
            fromConfig.h1DirectionAlignmentMode = H1_DIRECTION_ALIGNMENT_D1_TO_H1;
            fromConfig.h1Ema200ConfirmationMode = H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED;
        }

        applyStrengthFilter(fromConfig, fromTimeFrame, fromM1Filter, fromM5Filter,
            fromM15Filter, fromM5MinimumRankDifference);
    }

private:
    /**
     * H1共通条件を決める前に、時間足別の波動・EMA200設定を確定する。
     */
    static void applyWaveSettings(ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        fromConfig.m15D1ToM15EntryPolicyEnabled = fromTimeFrame == PERIOD_M15;
        fromConfig.h1D1ToH1EntryPolicyEnabled = fromTimeFrame == PERIOD_H1;
        fromConfig.h1Mn1AndW1Ema200Required = false;
        fromConfig.h1H4WaveRestrictionEnabled = !fromConfig.h1D1ToH1EntryPolicyEnabled
            && !fromConfig.m15D1ToM15EntryPolicyEnabled;
        fromConfig.m5Mn1AndW1Ema200Required = false;
        fromConfig.m5D1ToM5EntryPolicyEnabled = fromTimeFrame == PERIOD_M5;
    }

    /**
     * 対象足の通貨強弱フィルターだけを上書きし、M5では最低順位差も反映する。
     */
    static void applyStrengthFilter(ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const bool fromM1Filter, const bool fromM5Filter, const bool fromM15Filter,
            const int fromM5MinimumRankDifference) {
        fromConfig.m15LongMediumCurrencyStrengthEnabled = false;
        if (fromTimeFrame == PERIOD_M1) {
            fromConfig.currencyStrengthEntryFilterEnabled = fromM1Filter;
        } else if (fromTimeFrame == PERIOD_M5) {
            fromConfig.currencyStrengthEntryFilterEnabled = fromM5Filter;
            fromConfig.m5CurrencyStrengthMinimumRankDifference = fromM5MinimumRankDifference;
        } else if (fromTimeFrame == PERIOD_M15) {
            fromConfig.currencyStrengthEntryFilterEnabled = fromM15Filter;
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_TIME_FRAME_POLICY_MQH
