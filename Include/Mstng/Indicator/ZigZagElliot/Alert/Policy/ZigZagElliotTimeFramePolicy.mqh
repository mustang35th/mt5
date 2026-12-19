//+------------------------------------------------------------------+
//|                                  ZigZagElliotTimeFramePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TIME_FRAME_POLICY_MQH
#define MSTNG_ZIGZAG_ELLIOT_TIME_FRAME_POLICY_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版のチャート時間足に応じて、波動・EMA200・通貨強弱の設定を適用する。
 * List・Monitor・EAが使う共通設定の初期値には影響しない。
 */
class ZigZagElliotTimeFramePolicy {
public:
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
