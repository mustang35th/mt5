//+------------------------------------------------------------------+
//|                             ExpertAdvisorMtf3In3M15Indicator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M15_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M15_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M15.mqh>
#include <Mstng\ExpertAdvisor\H1W1ConfirmationDecision.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3HigherTimeFrameDecision.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3IndicatorEntryFilter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotEntryPolicy.mqh>

/**
 * 通常版M15の判定。M15の片足補正・GMMA・通知を継承し、M5と同じ段階で
 * H4 EMA200とH1親波の値幅を確認する。EA・ListのM15には適用しない。
 */
class ExpertAdvisorMtf3In3M15Indicator : public ExpertAdvisorMtf3In3M15 {
public:
    /**
     * 通常版のRun設定と同じ上位足条件を使用する。FE・距離・長中期限定の制限は使わない。
     */
    ExpertAdvisorMtf3In3M15Indicator(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig)
            : ExpertAdvisorMtf3In3M15(fromMarketContext, true, fromConfig.h1DirectionCorrectionEnabled,
                fromConfig.m15H4MaxFibonacciExpansionPercent, fromConfig.m15H1MaxFibonacciExpansionPercent,
                fromConfig.h1Mn1AndW1Ema200Required, fromConfig.h1H4WaveRestrictionEnabled,
                fromConfig.m15CurrencyEma200DistanceEnabled, fromConfig.m15LongMediumCurrencyStrengthEnabled) {
        this.h1W1ConfirmationMode = fromConfig.h1W1ConfirmationMode;
        this.h1DirectionAlignmentMode = fromConfig.h1DirectionAlignmentMode;
        this.h1Ema200ConfirmationMode = fromConfig.h1Ema200ConfirmationMode;
    }

protected:
    /**
     * 有効な長中期・中短期順位について、両期間の方向一致だけを要求する。
     */
    virtual bool isCurrencyStrengthDirectionOnly() override {
        return true;
    }

    /**
     * 採用分析のD1からM15を確認する。補正した1足だけ元の実測方向との差を許可する。
     */
    virtual bool isTimeFrameAnalysisDirectionConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M15 || this.elliotAll == NULL) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        ENUM_TIMEFRAMES corrected = this.getCorrectionTimeFrame();
        ElliotAll *source = this.getSourceElliotAll();
        ENUM_TIMEFRAMES frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};
        for (int i = 0; i < ArraySize(frames); i++) {
            Elliot *analysis = this.elliotAll.getElliot(frames[i]);
            if (analysis == NULL || analysis.marketContext.symbolName != this.marketContext.symbolName) {
                return false;
            }

            if (frames[i] == corrected) {
                if (source == NULL || frames[i] == PERIOD_M15 || !decision.isCorrectedDirectionStateValid(
                        analysis, source.getElliot(frames[i]), frames[i], this.isBuy)) {
                    return false;
                }
            } else if (!decision.isDirectionStateValid(analysis, frames[i]) || analysis.isBuy != this.isBuy) {
                return false;
            }
        }

        return true;
    }

    /**
     * 採用したD1の波動方向と、H1・M15の主波をシグナル回数の加算前に確認する。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (this.elliotAll == NULL || !this.isEntryWave(this.elliotAll.getElliot(PERIOD_H1))
                || !this.isEntryWave(this.elliotCurrent)) {
            return false;
        }

        Elliot *d1 = this.elliotAll.getElliot(PERIOD_D1);

        return d1 != NULL && d1.getLatestWave() != NULL && d1.getLatestPoint() != NULL
            && d1.getLatestWave().isUptrend == this.isBuy;
    }

    /**
     * 副次波や再カウント前のFEにかかわらず、主波1・3・5を許可する。
     */
    virtual bool isEntryWave(Elliot *fromElliot) override {
        if (fromElliot == NULL || (fromElliot.marketContext.timeFrame != PERIOD_H1
                && fromElliot.marketContext.timeFrame != PERIOD_M15)) {
            return false;
        }

        ZigZagPoint *point = fromElliot.getLatestPoint();

        return point != NULL && (point.elliotLabel == "1" || point.elliotLabel == "3" || point.elliotLabel == "5");
    }

    /**
     * H1の実測EMA200方向を確認する。H1の売買方向補正で実測値を変更しない。
     */
    virtual bool isTimeFrameEma200ConditionMatched() override {
        Mtf3In3HigherTimeFrameDecision decision;
        ElliotAll *source = this.getSourceElliotAll();

        if (source == NULL || !source.isAnalysisSucceeded) {
            return false;
        }

        Elliot *h1 = source.getElliot(PERIOD_H1);
        if (!decision.isEma200DirectionMatched(h1, PERIOD_H1, this.isBuy)
                || h1.marketContext.symbolName != this.marketContext.symbolName) {
            return false;
        }

        double price = h1.oscillator.ema200.ema200Shift1;

        return MathIsValidNumber(price) && price != EMPTY_VALUE && price > 0.0;
    }

    /**
     * H1・H4の実測EMA200を初回消費前に確認する。
     */
    virtual Mtf3In3JudgeStep evaluateEma200JudgeStep() override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM15();

        return Mtf3In3IndicatorEntryFilter::evaluateEma200(this.isTimeFrameEma200ConditionMatched(),
            policy.requireH4Ema200, this.getSourceElliotAll(), this.marketContext.symbolName, this.isBuy);
    }

    /**
     * D1波動方向は主波判定で確認済み。従来のH1波動方向・W1確認は追加しない。
     */
    virtual bool isTimeFrameHigherConfirmationConditionMatched() override {
        H1W1ConfirmationDecision decision;

        return decision.evaluate(this.h1W1ConfirmationMode, this.isBuy, NULL, this.w1ConfirmationResult);
    }

    /**
     * 初回シグナルの成立後、採用したH1親波の値幅だけでENTRYを制限する。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM15();

        return Mtf3In3IndicatorEntryFilter::isH1RangeAllowed(this.elliotAll, this.isBuy,
            policy.limitH1Range, policy.rangeMode, this.marketContext,
            this.entryH1Range, this.logger, fromRejectReason);
    }
};

#endif // MSTNG_EXPERT_ADVISOR_MTF3_IN3_M15_INDICATOR_MQH
