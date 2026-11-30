#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M1_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M1_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M1.mqh>
#include <Mstng\Oscillator\Gmma.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>

/**
 * 通常版M1でM5型の方向・通貨強弱条件と、M5確定足・M1のGMMAを確認する。
 * 波動・距離・スプレッド・回数管理は既存M1判定を使用する。
 */
class ExpertAdvisorMtf3In3M1Indicator : public ExpertAdvisorMtf3In3M1 {
public:
    /**
     * 通常版専用条件を初期化する。上位足補正のON/OFFは従来inputを使用する。
     */
    ExpertAdvisorMtf3In3M1Indicator(MarketContext &fromMarketContext,
            bool fromIsDrawArrow = true, bool fromDirectionCorrectionEnabled = true)
        : ExpertAdvisorMtf3In3M1(fromMarketContext, fromIsDrawArrow,
            H1_W1_CONFIRMATION_OBSERVE_ONLY, H1_DIRECTION_ALIGNMENT_D1_TO_H1,
            H1_EMA200_CONFIRMATION_H1_ONLY, fromDirectionCorrectionEnabled) {
        this.lastGmmaState = "";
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
     * 有効かつ対象時刻に一致した両期間の通貨強弱方向だけを要求する。
     */
    virtual bool isCurrencyStrengthDirectionOnly() override {
        return true;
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
     * M5確定足のトレンド・クロス、M1のトレンド・クロスを順に確認する。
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

        string reason = "GMMA_PASSED";
        Mtf3In3JudgeStep step = MTF3IN3_JUDGE_PASSED;
        if (!this.isGmmaCountMatched(m5Trend)) {
            reason = "M5_GMMA_TREND_WAIT";
            step = MTF3IN3_JUDGE_GMMA_TREND;
        } else if (!this.isGmmaCountMatched(m5Cross)) {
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
            this.logger.info(__FUNCTION__, StringFormat(
                "M1 GMMA symbol=%s side=%s reason=%s M5Shift=1 M5Trend=%d M5Cross=%d M1Trend=%d M1Cross=%d",
                this.marketContext.symbolName, side, fromReason,
                fromM5Trend, fromM5Cross, fromM1Trend, fromM1Cross));
            this.lastGmmaState = state;
        }

        return fromStep;
    }
};

#endif
