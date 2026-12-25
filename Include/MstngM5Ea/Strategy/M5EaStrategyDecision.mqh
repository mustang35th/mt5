//+------------------------------------------------------------------+
//|                                         M5EaStrategyDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_STRATEGY_DECISION_MQH
#define MSTNGM5EA_STRATEGY_DECISION_MQH

#include <MstngEaCommon\Strategy\EaStrategyEvaluator.mqh>
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3M5Policy.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#else
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotStrategyFactory.mqh>
#endif
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionResult.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionValidator.mqh>
#include <MstngEaCommon\Strategy\EaStrategySnapshotBuilder.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>
#include <MstngM5Ea\Strategy\M5EaStrategySnapshot.mqh>

/**
 * 通常版ZigZagElliotのM5判定に保存済み回数を接続する。
 * 元分析の回数キーを固定し、採用分析のSL・診断値を所有権解放前にコピーする。
 */
class M5EaStrategyDecision : public EaStrategySnapshotBuilder {
public:
    /**
     * M5までの時間足を判定と記録の対象にする。
     */
    M5EaStrategyDecision(const int fromMinimumRankDifference = 4)
            : EaStrategySnapshotBuilder(PERIOD_M5) {
        this.configuredRankDifference = fromMinimumRankDifference;
    }

    /**
     * Judgeを実行せず、元M5のシグナル識別キーと価格を取り出す。
     */
    bool prepare(ElliotAll *fromElliotAll, const datetime fromBarTime,
            M5EaStrategySnapshot &fromSnapshot) {
        return this.prepareSource(fromElliotAll, fromBarTime, fromSnapshot, "M5_EA_ANALYSIS_V1");
    }

    /**
     * 保存済み回数を復元し、既存のJudge・加算・初回Entryを1回実行する。
     * Judge不成立も正常終了とし、補正生成失敗時には回数を消費しない。
     */
    bool evaluate(ElliotAll *fromElliotAll, const int fromPreviousCount,
            M5EaStrategySnapshot &fromSnapshot,
            const int fromMinimumRankDifference) {
        if (!EaStrategyDecisionValidator::validateCount(fromPreviousCount, fromSnapshot)) {
            return false;
        }

        int minimumRankDifference = 1;
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        minimumRankDifference = fromMinimumRankDifference;
#endif
        if (minimumRankDifference < 1 || minimumRankDifference > 7) {
            fromSnapshot.reasonCode = "RANK_DIFFERENCE_INVALID";

            return false;
        }

        bool analysisAvailable = this.isAnalysisAvailable(fromElliotAll);
        if (!EaStrategyDecisionValidator::validateSnapshot(
                fromElliotAll, fromSnapshot, PERIOD_M5, analysisAvailable)) {
            return false;
        }

        MarketContext context = fromElliotAll.marketContext;
        SignalCount signalCount(context);
        if (!EaStrategyDecisionValidator::restoreSignalCount(signalCount, fromPreviousCount, fromSnapshot)) {
            return false;
        }

#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        ExpertAdvisorMtf3In3Config config;
        Mtf3In3M5Policy::apply(config, false, minimumRankDifference);
        ExpertAdvisorMTF_3in3 *strategy = ExpertAdvisorMtf3In3Factory::create(context, config);
#else
        ExpertAdvisorMTF_3in3 *strategy = ZigZagElliotStrategyFactory::createM5(context, false);
#endif
        EaStrategyEvaluator evaluator(strategy);
        if (!evaluator.analyze(fromElliotAll, signalCount, fromSnapshot)) {
            return false;
        }

        fromSnapshot.correctionTimeFrame = strategy.getCorrectionTimeFrame();
        string judgmentRejectReason = strategy.getJudgmentAnalysisRejectReason();
        ElliotAll *judgment = strategy.getJudgmentElliotAll();
        this.captureJudgmentPivot(judgment, fromSnapshot);

        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "M5_D1_TO_M5_POLICY", "1");
#ifdef MSTNG_M5_D1_RELAXED_COMPARISON
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "D1_DIRECTION_REQUIRED", "0");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "DIRECTION_ALIGNMENT_MODE",
            "D1_OPTIONAL_H4_H1_M15_ONE_CORRECTION");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "EMA200_CONFIRMATION_MODE", "H1_M15_M5_REQUIRED");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "STRENGTH_CONDITION", "BOTH_DIRECTION_AND_EACH_GAP_OR_END_RANK");
#else
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "D1_DIRECTION_REQUIRED", "1");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "DIRECTION_ALIGNMENT_MODE",
            "D1_H4_H1_M15_ONE_CORRECTION");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "EMA200_CONFIRMATION_MODE",
            M5EaConfig::getEma200ConfirmationMode());
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "D1_WAVE_DIRECTION_REQUIRED", "1");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "M5_WAVE3_MAX_FE_PERCENT", "NONE");
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "H1_RANGE_FILTER_MODE",
            M5EaConfig::getH1RangeFilterMode());
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "STRENGTH_CONDITION", "BOTH_DIRECTION_ONLY");
#endif
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "MINIMUM_RANK_DIFFERENCE",
            IntegerToString(minimumRankDifference));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "CORRECTION_TIME_FRAME",
            EnumToString(fromSnapshot.correctionTimeFrame));
        this.appendAnalysisSnapshot(fromSnapshot.analysisSnapshotText, "SELECTED", judgment);
#ifndef MSTNG_M5_D1_RELAXED_COMPARISON
        if (fromSnapshot.isJudgmentAnalysisAvailable) {
            H1RangeWarning entryRange = strategy.getEntryH1Range();
            this.appendH1Snapshot(fromSnapshot.analysisSnapshotText, judgment.getElliot(PERIOD_H1),
                fromSnapshot.alertResult.isEntryEvaluated, entryRange);
        }
#endif
        this.appendCurrencyStrengthSnapshot(fromSnapshot.analysisSnapshotText, fromElliotAll);

        evaluator.release();

        EaStrategyDecisionResult::apply(fromSnapshot, fromSnapshot.isJudgmentAnalysisAvailable, judgmentRejectReason);

        return true;
    }

    /**
     * Strategy初期化時の設定を使い、共通の評価処理から判定する。
     */
    bool evaluate(ElliotAll *fromElliotAll, const int fromPreviousCount, M5EaStrategySnapshot &fromSnapshot) {
        return this.evaluate(fromElliotAll, fromPreviousCount, fromSnapshot, this.configuredRankDifference);
    }

private:
    /** 比較検証用の通貨順位差。 */
    int configuredRankDifference;
};

#endif
