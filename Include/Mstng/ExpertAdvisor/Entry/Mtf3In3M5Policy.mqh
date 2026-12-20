//+------------------------------------------------------------------+
//|                                              Mtf3In3M5Policy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3IN3_M5_POLICY_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3IN3_M5_POLICY_MQH

#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Config.mqh>

/**
 * 過去のD1緩和比較用にM5判定の生成設定を保持する。
 * 通常版ZigZagElliotとMstngM5EaはZigZagElliotStrategyFactory::createM5を使用する。
 */
class Mtf3In3M5Policy {
public:
    /**
     * M5専用の判定を有効にする。比較版固有の条件は派生クラスが適用する。
     *
     * @param fromConfig 反映先の生成設定。
     * @param fromDrawArrow シグナル描画を使用する場合true。
     * @param fromMinimumRankDifference 各期間の最低順位差。
     */
    static void apply(ExpertAdvisorMtf3In3Config &fromConfig,
            const bool fromDrawArrow, const int fromMinimumRankDifference) {
        fromConfig.isDrawArrow = fromDrawArrow;
        fromConfig.m5Mn1AndW1Ema200Required = false;
        fromConfig.m5D1ToM5EntryPolicyEnabled = true;
        fromConfig.m5CurrencyStrengthMinimumRankDifference = fromMinimumRankDifference;
    }
};

#endif
