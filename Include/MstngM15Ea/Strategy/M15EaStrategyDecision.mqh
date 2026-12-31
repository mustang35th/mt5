//+------------------------------------------------------------------+
//|                                        M15EaStrategyDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_STRATEGY_DECISION_MQH
#define MSTNGM15EA_STRATEGY_DECISION_MQH

#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaIndicatorResultRecorder.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionPolicy.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionResult.mqh>
#include <MstngEaCommon\Strategy\EaStrategyEvaluator.mqh>
#include <MstngEaCommon\Strategy\EaStrategySnapshotBuilder.mqh>
#include <MstngM15Ea\Strategy\M15EaStrategySnapshot.mqh>

/**
 * 通常版ZigZagElliotのM15判定に保存済み回数を接続する。
 * 元分析の回数キーを固定し、採用分析のSL・診断値を所有権解放前にコピーする。
 */
class M15EaStrategyDecision : public EaStrategySnapshotBuilder {
public:
    /**
     * M15までの時間足を判定と記録の対象にする。
     */
    M15EaStrategyDecision(const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8, const bool fromUseIndicator = false)
            : EaStrategySnapshotBuilder(PERIOD_M15) {
        this.useIndicator = fromUseIndicator;
        this.directionCorrectionEnabled = fromDirectionCorrectionEnabled;
        this.h4Limit = fromH4MaxFibonacciExpansionPercent;
        this.h1Limit = fromH1MaxFibonacciExpansionPercent;
    }

    /**
     * Judgeを実行せず、元M15のシグナル識別キーと価格を取り出す。
     */
    bool prepare(ElliotAll *fromElliotAll, const datetime fromBarTime,
            M15EaStrategySnapshot &fromSnapshot) {
        return this.prepareSource(fromElliotAll, fromBarTime, fromSnapshot, "M15_EA_ANALYSIS_V1");
    }

    /**
     * 保存済み回数を復元し、既存のJudge・加算・初回Entryを1回実行する。
     * Judge不成立も正常終了とし、補正生成失敗時には回数を消費しない。
     */
    bool evaluate(ElliotAll *fromElliotAll, const int fromPreviousCount,
            M15EaStrategySnapshot &fromSnapshot,
            const bool fromDirectionCorrectionEnabled,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        EaStrategyDecisionPolicy policy(PERIOD_M15, this.useIndicator, fromDirectionCorrectionEnabled);
        policy.h4Limit = fromH4MaxFibonacciExpansionPercent;
        policy.h1Limit = fromH1MaxFibonacciExpansionPercent;

        if (!this.validateDecision(fromElliotAll, fromPreviousCount, fromSnapshot, policy.minimumRankDifference)) {
            return false;
        }

        SignalCount signalCount(fromElliotAll.marketContext);
        EaStrategyEvaluator evaluator;
        ExpertAdvisorMTF_3in3 *strategy = evaluator.evaluate(policy, fromElliotAll, signalCount, fromPreviousCount, fromSnapshot);
        if (strategy == NULL) {
            return false;
        }

        ElliotAll *judgment = this.captureJudgment(strategy, fromSnapshot);

        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "DIRECTION_CORRECTION_ENABLED",
            IntegerToString((int)fromDirectionCorrectionEnabled));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "H4_MAX_FE_PERCENT",
            EaTextUtil::snapshotNumber(fromH4MaxFibonacciExpansionPercent));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "H1_MAX_FE_PERCENT",
            EaTextUtil::snapshotNumber(fromH1MaxFibonacciExpansionPercent));
        this.appendJudgment(fromSnapshot.analysisSnapshotText, fromSnapshot.correctionTimeFrame, judgment);

        string judgmentRejectReason = "";
        if (this.useIndicator) {
            judgmentRejectReason = strategy.getJudgmentAnalysisRejectReason();
        }

        EaStrategyDecisionResult::apply(fromSnapshot, fromSnapshot.isJudgmentAnalysisAvailable, judgmentRejectReason);
        if (this.useIndicator) {
            EaIndicatorResultRecorder::recordIndicatorResult(fromSnapshot, strategy, fromElliotAll, judgment);
        }

        evaluator.release();

        return true;
    }

    /**
     * Strategy初期化時の設定を使い、共通の評価処理から判定する。
     */
    bool evaluate(ElliotAll *fromElliotAll, const int fromPreviousCount, M15EaStrategySnapshot &fromSnapshot) {
        return this.evaluate(fromElliotAll, fromPreviousCount, fromSnapshot,
            this.directionCorrectionEnabled, this.h4Limit, this.h1Limit);
    }

private:
    /** 統合EAでは通常版の条件を使う。 */
    bool useIndicator;

    /** 上位足方向補正の有効設定。 */
    bool directionCorrectionEnabled;

    /** H4のFE上限。 */
    double h4Limit;

    /** H1のFE上限。 */
    double h1Limit;
};

#endif
