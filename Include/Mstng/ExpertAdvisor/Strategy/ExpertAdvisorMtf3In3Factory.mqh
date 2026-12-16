//+------------------------------------------------------------------+
//|                                  ExpertAdvisorMtf3In3Factory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_FACTORY_MQH
#define MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_FACTORY_MQH

#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Config.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3H1.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M1.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M15.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M5.mqh>

/**
 * 現在時間足に対応するMTF_3in3判定クラスを生成する。
 *
 * H1・M15はH1共通ポリシーに固定し、確認モード引数による上書きを受け付けない。
 * H1・M15は明示指定によりMN1方向とW1 EMA200の両方を必須にできる。
 * 確認モード引数はその他の従来互換経路のために維持する。
 * 呼び出し元のH1設定記録も共通ポリシーから生成すること。
 *
 * M1は明示指定時だけM5・M1の波動番号条件とEMA200条件なしの専用クラスを生成する。
 * M1の方向補正は別指定で有効化し、D1・M5必須でH4・H1・M15の逆方向1足を補正する。
 * H1・M15・M5および明示指定のM1以外は、従来互換の共通クラスを生成する。
 */
class ExpertAdvisorMtf3In3Factory {
public:
    /**
     * 名前付きの設定から、対象時間足に対応するMTF_3in3判定クラスを生成する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromConfig 判定クラスの生成設定。
     * @return 呼び出し側が所有するMTF_3in3判定クラス。
     */
    static ExpertAdvisorMTF_3in3 *create(
        MarketContext &fromMarketContext,
        const ExpertAdvisorMtf3In3Config &fromConfig
    ) {
        if (fromMarketContext.timeFrame == PERIOD_H1) {
            return new ExpertAdvisorMtf3In3H1(
                fromMarketContext,
                fromConfig.isDrawArrow,
                fromConfig.h1DirectionCorrectionEnabled,
                fromConfig.h1Mn1AndW1Ema200Required,
                fromConfig.h1H4WaveRestrictionEnabled
            );
        }

        if (fromMarketContext.timeFrame == PERIOD_M15) {
            return new ExpertAdvisorMtf3In3M15(
                fromMarketContext,
                fromConfig.isDrawArrow,
                fromConfig.h1DirectionCorrectionEnabled,
                fromConfig.m15H4MaxFibonacciExpansionPercent,
                fromConfig.m15H1MaxFibonacciExpansionPercent,
                fromConfig.h1Mn1AndW1Ema200Required,
                fromConfig.h1H4WaveRestrictionEnabled,
                fromConfig.m15CurrencyEma200DistanceEnabled,
                fromConfig.m15LongMediumCurrencyStrengthEnabled
            );
        }

        if (fromMarketContext.timeFrame == PERIOD_M5) {
            return new ExpertAdvisorMtf3In3M5(
                fromMarketContext,
                fromConfig.isDrawArrow,
                fromConfig.m5Mn1AndW1Ema200Required,
                fromConfig.m5D1ToM5EntryPolicyEnabled,
                fromConfig.m5CurrencyStrengthMinimumRankDifference
            );
        }

        if (fromMarketContext.timeFrame == PERIOD_M1 && fromConfig.m1M5AndM1WavePolicyEnabled) {
            return new ExpertAdvisorMtf3In3M1(
                fromMarketContext,
                fromConfig.isDrawArrow,
                fromConfig.h1W1ConfirmationMode,
                fromConfig.h1DirectionAlignmentMode,
                fromConfig.h1Ema200ConfirmationMode,
                fromConfig.m1DirectionCorrectionEnabled
            );
        }

        return new ExpertAdvisorMTF_3in3(
            fromMarketContext,
            fromConfig.isDrawArrow,
            fromConfig.h1W1ConfirmationMode,
            fromConfig.h1DirectionAlignmentMode,
            fromConfig.h1Ema200ConfirmationMode
        );
    }

    /**
     * 従来の位置引数を名前付き設定へ写し、互換呼び出しとして判定クラスを生成する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromH1W1ConfirmationMode H1以外の互換経路へ渡すW1確認モード。
     * @param fromH1DirectionAlignmentMode H1以外の互換経路へ渡す方向一致モード。
     * @param fromH1Ema200ConfirmationMode H1以外の互換経路へ渡すEMA200確認モード。
     * @param fromH1DirectionCorrectionEnabled H1はD1・H4、M15はD1・H4・H1の片足方向補正を使用する場合true。
     * @param fromM15H4MaxFibonacciExpansionPercent M15で使用するH4のFE上限（%）。0は制限なし。
     * @param fromM15H1MaxFibonacciExpansionPercent M15で使用するH1のFE上限（%）。0は制限なし。
     * @param fromH1Mn1AndW1Ema200Required H1・M15でMN1方向とW1 EMA200の両方を必須にする場合true。
     * @param fromH1H4WaveRestrictionEnabled H1・M15でH4の波番号と第5波構造を制限する場合true。
     * @param fromM5Mn1AndW1Ema200Required M5でMN1方向とW1 EMA200の両方を必須にする場合true。
     * @param fromM5D1ToM5EntryPolicyEnabled M5で補正なしのD1〜M5方向一致とH1・M15・M5のEMA200方向一致を必須にする場合true。
     * @param fromM5CurrencyStrengthMinimumRankDifference 通常版M5で両期間の各OR判定に使用する最低順位差。
     * @param fromM15CurrencyEma200DistanceEnabled M15で通貨別EMA200距離上限を使用する場合true。
     * @param fromM15LongMediumCurrencyStrengthEnabled M15の通貨強弱を長中期の順位差2以上または方向に合う1位・8位で判定する場合true。
     * @param fromM1M5AndM1WavePolicyEnabled M1でM5・M1の主波1・3・5を用いる専用条件を使用する場合true。
     * @param fromM1DirectionCorrectionEnabled M1専用条件でH4・H1・M15の逆方向1足を補正する場合true。
     * @return 呼び出し側が所有するMTF_3in3判定クラス。
     */
    static ExpertAdvisorMTF_3in3 *create(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow = true,
        H1W1ConfirmationMode fromH1W1ConfirmationMode =
            H1_W1_CONFIRMATION_OBSERVE_ONLY,
        H1DirectionAlignmentMode fromH1DirectionAlignmentMode =
            H1_DIRECTION_ALIGNMENT_D1_TO_H1,
        H1Ema200ConfirmationMode fromH1Ema200ConfirmationMode =
            H1_EMA200_CONFIRMATION_H1_ONLY,
        bool fromH1DirectionCorrectionEnabled = false,
        double fromM15H4MaxFibonacciExpansionPercent = 0.0,
        double fromM15H1MaxFibonacciExpansionPercent = 0.0,
        bool fromH1Mn1AndW1Ema200Required = false,
        bool fromH1H4WaveRestrictionEnabled = true,
        bool fromM5Mn1AndW1Ema200Required = false,
        bool fromM5D1ToM5EntryPolicyEnabled = false,
        int fromM5CurrencyStrengthMinimumRankDifference = 4,
        bool fromM15CurrencyEma200DistanceEnabled = false,
        bool fromM15LongMediumCurrencyStrengthEnabled = false,
        bool fromM1M5AndM1WavePolicyEnabled = false,
        bool fromM1DirectionCorrectionEnabled = false
    ) {
        ExpertAdvisorMtf3In3Config config;
        config.isDrawArrow = fromIsDrawArrow;
        config.h1W1ConfirmationMode = fromH1W1ConfirmationMode;
        config.h1DirectionAlignmentMode = fromH1DirectionAlignmentMode;
        config.h1Ema200ConfirmationMode = fromH1Ema200ConfirmationMode;
        config.h1DirectionCorrectionEnabled = fromH1DirectionCorrectionEnabled;
        config.m15H4MaxFibonacciExpansionPercent = fromM15H4MaxFibonacciExpansionPercent;
        config.m15H1MaxFibonacciExpansionPercent = fromM15H1MaxFibonacciExpansionPercent;
        config.h1Mn1AndW1Ema200Required = fromH1Mn1AndW1Ema200Required;
        config.h1H4WaveRestrictionEnabled = fromH1H4WaveRestrictionEnabled;
        config.m5Mn1AndW1Ema200Required = fromM5Mn1AndW1Ema200Required;
        config.m5D1ToM5EntryPolicyEnabled = fromM5D1ToM5EntryPolicyEnabled;
        config.m5CurrencyStrengthMinimumRankDifference = fromM5CurrencyStrengthMinimumRankDifference;
        config.m15CurrencyEma200DistanceEnabled = fromM15CurrencyEma200DistanceEnabled;
        config.m15LongMediumCurrencyStrengthEnabled = fromM15LongMediumCurrencyStrengthEnabled;
        config.m1M5AndM1WavePolicyEnabled = fromM1M5AndM1WavePolicyEnabled;
        config.m1DirectionCorrectionEnabled = fromM1DirectionCorrectionEnabled;

        return ExpertAdvisorMtf3In3Factory::create(fromMarketContext, config);
    }
};

#endif // MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_FACTORY_MQH
