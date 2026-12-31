//+------------------------------------------------------------------+
//|                                     EaStrategyDecisionPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_STRATEGY_DECISION_POLICY_MQH
#define MSTNG_EA_STRATEGY_DECISION_POLICY_MQH

#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3M5Policy.mqh>
#else
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#endif
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#ifndef MSTNG_M5_D1_RELAXED_COMPARISON
#include <MstngEaCommon\Strategy\EaIndicatorPolicy.mqh>
#endif

/**
 * 統合EA・時間足別EA・比較用M5の生成条件を判定ごとに保持する。
 */
class EaStrategyDecisionPolicy {
public:
    /** 比較用M5の順位差。通常版は1で固定する。 */
    int minimumRankDifference;

    /** 単体M15のH4上限。 */
    double h4Limit;

    /** 単体M15のH1上限。 */
    double h1Limit;

    /**
     * M5は補正あり、M15とH1は入力に従う。
     */
    EaStrategyDecisionPolicy(const ENUM_TIMEFRAMES fromPeriod, const bool fromUseIndicator,
            const bool fromCorrection = true) {
        this.period = fromPeriod;
        this.useIndicator = fromUseIndicator;
        this.correction = fromCorrection;
        this.minimumRankDifference = 1;
        this.h4Limit = 0.0;
        this.h1Limit = 0.0;
    }

    /**
     * 回数復元後に1回だけ生成する。統合EAの生成失敗時に単体EAへ切り替えない。
     */
    ExpertAdvisorMTF_3in3 *create(MarketContext &fromContext, const bool fromStrength) const {
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        ExpertAdvisorMtf3In3Config config;
        Mtf3In3M5Policy::apply(config, false, this.minimumRankDifference);

        return ExpertAdvisorMtf3In3Factory::create(fromContext, config);
#else
        if (this.useIndicator) {
            return EaIndicatorPolicy::create(fromContext, this.correction, fromStrength);
        }

        if (this.period == PERIOD_M5) {
            return EaIndicatorPolicy::create(fromContext);
        }

        if (this.period == PERIOD_M15) {
            return ExpertAdvisorMtf3In3Factory::create(
                fromContext, false, Mtf3In3H1Policy::getW1ConfirmationMode(),
                Mtf3In3H1Policy::getDirectionAlignmentMode(),
                Mtf3In3H1Policy::getEma200ConfirmationMode(),
                this.correction, this.h4Limit, this.h1Limit
            );
        }

        if (this.period == PERIOD_H1) {
            return ExpertAdvisorMtf3In3Factory::create(
                fromContext, false, Mtf3In3H1Policy::getW1ConfirmationMode(),
                Mtf3In3H1Policy::getDirectionAlignmentMode(),
                Mtf3In3H1Policy::getEma200ConfirmationMode()
            );
        }

        return NULL;
#endif
    }

private:
    /** 単体EAの判定時間足。 */
    ENUM_TIMEFRAMES period;

    /** 統合EAの判定を使う場合true。 */
    bool useIndicator;

    /** 上位足の方向補正を許可する場合true。 */
    bool correction;
};

#endif // MSTNG_EA_STRATEGY_DECISION_POLICY_MQH
