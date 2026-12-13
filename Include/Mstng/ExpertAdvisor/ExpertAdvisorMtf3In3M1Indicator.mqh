//+------------------------------------------------------------------+
//|                              ExpertAdvisorMtf3In3M1Indicator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M1_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M1_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M1.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3IndicatorEntryFilter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Oscillator\Gmma.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>

/**
 * M1で上位足方向・中短期通貨強弱とGMMAを確認する。通常版はM1のGMMAのみを使用する。
 * D1波動方向を追加確認し、M5・M1の波番号・距離・スプレッド・回数管理は既存M1判定を使用する。
 */
class ExpertAdvisorMtf3In3M1Indicator : public ExpertAdvisorMtf3In3M1 {
public:
    /**
     * 共通条件を初期化する。通常版・MonitorはM5 GMMA確認を省略する。
     */
    ExpertAdvisorMtf3In3M1Indicator(MarketContext &fromMarketContext,
            bool fromIsDrawArrow = true, bool fromDirectionCorrectionEnabled = true,
            bool fromM5GmmaRequired = true)
        : ExpertAdvisorMtf3In3M1(fromMarketContext, fromIsDrawArrow,
            H1_W1_CONFIRMATION_OBSERVE_ONLY, H1_DIRECTION_ALIGNMENT_D1_TO_H1,
            H1_EMA200_CONFIRMATION_H1_ONLY, fromDirectionCorrectionEnabled) {
        this.lastGmmaState = "";
        this.m5GmmaRequired = fromM5GmmaRequired;
    }

    /**
     * 再利用時に前回結果とGMMAログ状態を初期化し、新規生成時と同じ状態へ戻す。
     */
    virtual void resetForAnalysis() override {
        AbstractExpertAdvisor::resetForAnalysis();
        this.lastGmmaState = "";
    }

protected:
    /**
     * M5の元方向一致を維持し、D1も逆方向1足の補正対象に含める。
     */
    virtual bool isD1DirectionCorrectionAllowed() override {
        return true;
    }

    /**
     * 有効かつ対象時刻に一致した中短期の通貨強弱方向だけを要求する。
     */
    virtual bool isCurrencyStrengthDirectionOnly() override {
        return true;
    }

    /**
     * 中短期順位だけを取得必須とし、長中期の欠損を待機理由にしない。
     */
    virtual bool isCurrencyStrengthDataAvailable(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return fromExecutionInfo.isExactMediumShortM5Bar();
    }

    /**
     * 買いは中短期で基軸が決済より強く、売りは逆。長中期は参考表示として保持する。
     */
    virtual bool isCurrencyStrengthDirectionConditionMatched(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return fromExecutionInfo.isMediumShortDirectionAligned(this.isBuy);
    }

    /**
     * M5・M1の主波条件に加え、採用したD1波動の上下方向が売買方向と一致するか確認する。
     * BuySellの片足補正は維持し、D1補正時は再分析したWaveを使用する。D1の波番号は制限しない。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (!ExpertAdvisorMtf3In3M1::isTimeFrameWaveConditionMatched()
                || this.marketContext.timeFrame != PERIOD_M1 || this.elliotAll == NULL) {
            return false;
        }

        Elliot *d1 = this.elliotAll.getElliot(PERIOD_D1);
        if (d1 == NULL || d1.marketContext.timeFrame != PERIOD_D1
                || d1.marketContext.symbolName != this.marketContext.symbolName
                || d1.getLatestWave() == NULL || d1.getLatestPoint() == NULL) {
            return false;
        }

        return d1.getLatestWave().isUptrend == this.isBuy;
    }

    /**
     * H1・H4のEMA200方向をシグナル回数の加算前に確認する。
     */
    virtual Mtf3In3JudgeStep evaluateEma200JudgeStep() override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM1();

        return Mtf3In3IndicatorEntryFilter::evaluateEma200(this.isTimeFrameEma200ConditionMatched(),
            policy.requireH4Ema200, this.getSourceElliotAll(), this.marketContext.symbolName, this.isBuy);
    }

    /**
     * H1の実測EMA200方向がM1の売買方向に一致する場合だけ通過する。
     */
    virtual bool isTimeFrameEma200ConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M1 || this.elliotAll == NULL) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;

        return decision.isEma200DirectionMatched(this.elliotAll.getElliot(PERIOD_H1),
            PERIOD_H1, this.isBuy);
    }

    /**
     * 初回シグナル成立後、採用したH1親波の値幅でENTRYを判定する。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM1();

        return Mtf3In3IndicatorEntryFilter::isH1RangeAllowed(this.elliotAll, this.isBuy,
            policy.limitH1Range, policy.rangeMode, this.marketContext,
            this.entryH1Range, this.logger, fromRejectReason);
    }

    /**
     * M1のトレンド・クロスを確認する。指定時だけM5確定足も先に確認する。
     * GMMAは補正前の実測値を使い、シグナル回数を消費する前に判定する。
     */
    virtual Mtf3In3JudgeStep evaluateGmmaJudgeStep() override {
        int m5Trend = 0;
        int m5Cross = 0;
        int m1Trend = 0;
        int m1Cross = 0;
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (this.marketContext.timeFrame != PERIOD_M1 || sourceAnalysis == NULL
                || !sourceAnalysis.isAnalysisSucceeded) {
            return this.recordGmmaState("M1_GMMA_UNAVAILABLE", MTF3IN3_JUDGE_GMMA_TREND,
                m5Trend, m5Cross, m1Trend, m1Cross);
        }

        Elliot *m1 = sourceAnalysis.getElliot(PERIOD_M1);
        if (m1 == NULL || m1.marketContext.timeFrame != PERIOD_M1
                || m1.oscillator.marketContext.timeFrame != PERIOD_M1
                || m1.marketContext.symbolName != this.marketContext.symbolName) {
            return this.recordGmmaState("M1_GMMA_UNAVAILABLE", MTF3IN3_JUDGE_GMMA_TREND,
                m5Trend, m5Cross, m1Trend, m1Cross);
        }

        m1Trend = m1.oscillator.gmmaTrendCount;
        m1Cross = m1.oscillator.gmmaCrossCount;
        if (this.m5GmmaRequired) {
            OscillatorHandlePool *pool = sourceAnalysis.getOscillatorHandlePool();
            if (pool == NULL) {
                return this.recordGmmaState("M5_GMMA_UNAVAILABLE", MTF3IN3_JUDGE_GMMA_TREND,
                    m5Trend, m5Cross, m1Trend, m1Cross);
            }

            // 元分析のハンドルを借用し、判定終了時も共有プールの所有権を維持する。
            MarketContext m5Context(this.marketContext.symbolName, PERIOD_M5);
            Gmma confirmedM5Gmma(m5Context, pool.getGmmaHandlePool());
            double ema30 = 0.0;
            double ema60 = 0.0;
            if (!confirmedM5Gmma.getAnalysisValues(m5Context, m5Trend, m5Cross, ema30, ema60, 1)) {
                return this.recordGmmaState("M5_GMMA_UNAVAILABLE", MTF3IN3_JUDGE_GMMA_TREND,
                    m5Trend, m5Cross, m1Trend, m1Cross);
            }
        }

        string reason = "GMMA_PASSED";
        Mtf3In3JudgeStep step = MTF3IN3_JUDGE_PASSED;
        if (this.m5GmmaRequired && !this.isGmmaCountMatched(m5Trend)) {
            reason = "M5_GMMA_TREND_WAIT";
            step = MTF3IN3_JUDGE_GMMA_TREND;
        } else if (this.m5GmmaRequired && !this.isGmmaCountMatched(m5Cross)) {
            reason = "M5_GMMA_CROSS_WAIT";
            step = MTF3IN3_JUDGE_GMMA_CROSS;
        } else if (!this.isGmmaCountMatched(m1Trend)) {
            reason = "M1_GMMA_TREND_WAIT";
            step = MTF3IN3_JUDGE_GMMA_TREND;
        } else if (!this.isGmmaCountMatched(m1Cross)) {
            reason = "M1_GMMA_CROSS_WAIT";
            step = MTF3IN3_JUDGE_GMMA_CROSS;
        }

        return this.recordGmmaState(reason, step, m5Trend, m5Cross, m1Trend, m1Cross);
    }

private:
    /** M5確定足のGMMAを追加条件に使用する場合true。 */
    bool m5GmmaRequired;

    /** 同一方向・理由の連続ログを抑制するための直近状態。 */
    string lastGmmaState;

    /**
     * 既存GMMAと同じ継続値2以上の閾値を判定する。
     */
    bool isGmmaCountMatched(const int fromCount) {
        if (this.isBuy) {
            return fromCount >= 2;
        }

        return fromCount <= -2;
    }

    /**
     * 最初に止まった足と条件を状態変更時のINFOログに記録する。
     * GMMA不成立はシグナル前のためAlert DBへは保存しない。
     */
    Mtf3In3JudgeStep recordGmmaState(const string fromReason, const Mtf3In3JudgeStep fromStep,
            const int fromM5Trend, const int fromM5Cross, const int fromM1Trend, const int fromM1Cross) {
        string side = "SELL";
        if (this.isBuy) {
            side = "BUY";
        }

        string state = side + "|" + fromReason;
        if (state != this.lastGmmaState) {
            if (this.m5GmmaRequired) {
                this.logger.info(__FUNCTION__, StringFormat(
                    "M1 GMMA symbol=%s side=%s reason=%s M5Shift=1 M5Trend=%d M5Cross=%d M1Trend=%d M1Cross=%d",
                    this.marketContext.symbolName, side, fromReason,
                    fromM5Trend, fromM5Cross, fromM1Trend, fromM1Cross));
            } else {
                this.logger.info(__FUNCTION__, StringFormat(
                    "M1 GMMA symbol=%s side=%s reason=%s M1Trend=%d M1Cross=%d",
                    this.marketContext.symbolName, side, fromReason, fromM1Trend, fromM1Cross));
            }

            this.lastGmmaState = state;
        }

        return fromStep;
    }
};

#endif
