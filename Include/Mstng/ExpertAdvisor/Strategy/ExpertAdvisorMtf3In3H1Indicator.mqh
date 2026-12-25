//+------------------------------------------------------------------+
//|                              ExpertAdvisorMtf3In3H1Indicator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_H1_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_H1_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3HigherTimeFrameDecision.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3IndicatorEntryFilter.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationDecision.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3H1.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版H1の判定。元H1を基準とするD1・H4の片足補正と通知は従来版を継承し、
 * 初回を数える前に長中期順位・主波・実測EMA200を確認する。
 */
class ExpertAdvisorMtf3In3H1Indicator : public ExpertAdvisorMtf3In3H1 {
public:
    /**
     * 通常版のRunに記録する判定条件を適用する。
     */
    ExpertAdvisorMtf3In3H1Indicator(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig,
            const bool fromIsDrawArrow = true)
            : ExpertAdvisorMtf3In3H1(fromMarketContext, fromIsDrawArrow, fromConfig.h1DirectionCorrectionEnabled,
                fromConfig.h1Mn1AndW1Ema200Required, fromConfig.h1H4WaveRestrictionEnabled) {
        this.h1W1ConfirmationMode = fromConfig.h1W1ConfirmationMode;
        this.h1DirectionAlignmentMode = fromConfig.h1DirectionAlignmentMode;
        this.h1Ema200ConfirmationMode = fromConfig.h1Ema200ConfirmationMode;
    }

protected:
    /**
     * 順位差の大きさと増減条件は使用しない。
     */
    virtual bool isCurrencyStrengthDirectionOnly() override {
        return true;
    }

    /**
     * 対象M5の長中期順位だけを必要とする。
     */
    virtual bool isCurrencyStrengthDataAvailable(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return fromExecutionInfo.isExactLongMediumM5Bar();
    }

    /**
     * 買いは基軸通貨が強く、売りは決済通貨が強い場合に通過する。
     */
    virtual bool isCurrencyStrengthDirectionConditionMatched(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return fromExecutionInfo.isLongMediumDirectionAligned(this.isBuy);
    }

    /**
     * 採用分析のD1・H4・H1を確認する。元の実測方向と異なってよいのは補正した1足だけ。
     */
    virtual bool isTimeFrameAnalysisDirectionConditionMatched() override {
        ElliotAll *source = this.getSourceElliotAll();
        if (this.marketContext.timeFrame != PERIOD_H1 || this.elliotAll == NULL || source == NULL
                || source.elliotCurrent == NULL || source.elliotCurrent.isBuy != this.isBuy) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        ENUM_TIMEFRAMES corrected = this.getCorrectionTimeFrame();
        ENUM_TIMEFRAMES frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1};
        for (int i = 0; i < ArraySize(frames); i++) {
            Elliot *analysis = this.elliotAll.getElliot(frames[i]);
            if (analysis == NULL || analysis.marketContext.symbolName != this.marketContext.symbolName) {
                return false;
            }

            if (frames[i] == corrected) {
                if (frames[i] == PERIOD_H1 || !decision.isCorrectedDirectionStateValid(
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
     * H1の追加途中のZigZagポイントを除外する。
     */
    virtual bool isTimeFrameZigZagConfirmedConditionMatched() override {
        return this.expertAdvisorElliot.isZigZagConfirmed(this.elliotCurrent);
    }

    /**
     * H1の波動方向は共通判定で確認済み。採用したD1の波動方向とH1の主波を確認する。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        return this.elliotD1 != NULL && this.elliotD1.getLatestWave() != NULL
            && this.elliotD1.getLatestPoint() != NULL && this.elliotD1.getLatestWave().isUptrend == this.isBuy
            && this.isEntryWave(this.elliotCurrent);
    }

    /**
     * 副次波の有無や番号を問わず、H1の主波が第1波・第3波・第5波の場合だけ許可する。
     */
    virtual bool isEntryWave(Elliot *fromElliot) override {
        if (fromElliot == NULL || fromElliot.marketContext.timeFrame != PERIOD_H1 || fromElliot.getLatestWave() == NULL) {
            return false;
        }

        ZigZagPoint *point = fromElliot.getLatestPoint();

        return point != NULL && (point.elliotLabel == "1" || point.elliotLabel == "3" || point.elliotLabel == "5");
    }

    /**
     * 補正の有無にかかわらず、元分析のH4・H1 EMA200を使用する。
     */
    virtual bool isTimeFrameEma200ConditionMatched() override {
        ElliotAll *source = this.getSourceElliotAll();
        if (source == NULL || !source.isAnalysisSucceeded) {
            return false;
        }

        Elliot *h4 = source.getElliot(PERIOD_H4);
        Elliot *h1 = source.getElliot(PERIOD_H1);
        H1Ema200ConfirmationDecision decision;

        return this.hasEma200Price(h4) && this.hasEma200Price(h1)
            && decision.evaluate(this.h1Ema200ConfirmationMode, this.isBuy, h1, h4);
    }

    /**
     * 初回シグナル成立後に採用分析のH1親波の値幅を判定する。H4値幅・副次波は注意表示に限定する。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        return Mtf3In3IndicatorEntryFilter::isFrameRangeAllowed(PERIOD_H1, this.elliotAll,
            this.isBuy, this.marketContext, this.entryH1Range, this.logger, fromRejectReason);
    }

private:
    /**
     * 別銘柄・未取得・無効な実測値を除外する。
     */
    bool hasEma200Price(Elliot *fromElliot) {
        if (fromElliot == NULL || fromElliot.marketContext.symbolName != this.marketContext.symbolName) {
            return false;
        }

        double price = fromElliot.oscillator.ema200.ema200Shift1;

        return MathIsValidNumber(price) && price != EMPTY_VALUE && price > 0.0;
    }
};

#endif // MSTNG_EXPERT_ADVISOR_MTF3_IN3_H1_INDICATOR_MQH
