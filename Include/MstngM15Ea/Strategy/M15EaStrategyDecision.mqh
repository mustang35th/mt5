//+------------------------------------------------------------------+
//|                                        M15EaStrategyDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_STRATEGY_DECISION_MQH
#define MSTNGM15EA_STRATEGY_DECISION_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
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
    M15EaStrategyDecision() : EaStrategySnapshotBuilder(PERIOD_M15) {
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
            const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        if (fromPreviousCount < 0 || fromPreviousCount >= INT_MAX) {
            fromSnapshot.reasonCode = "SIGNAL_COUNT_INVALID";
            return false;
        }

        if (!this.isAnalysisAvailable(fromElliotAll)
                || fromSnapshot.signalReferenceTime <= 0
                || fromSnapshot.reasonCode != "NOT_EVALUATED") {
            fromSnapshot.reasonCode = "ANALYSIS_UNAVAILABLE";
            return false;
        }

        ZigZagPoint *pivot = fromElliotAll.elliotCurrent.getLatestPoint2();
        if (pivot == NULL || pivot.barTime != fromSnapshot.signalReferenceTime
                || pivot.rate != fromSnapshot.signalReferencePrice
                || pivot.isPeak != fromSnapshot.signalReferenceIsHigh
                || fromElliotAll.elliotCurrent.isBuy != fromSnapshot.isBuy) {
            fromSnapshot.reasonCode = "ANALYSIS_SNAPSHOT_CHANGED";
            return false;
        }

        MarketContext context = fromElliotAll.marketContext;
        SignalCount signalCount(context);
        if (!signalCount.restoreCount(fromSnapshot.signalReferenceTime,
                fromSnapshot.isBuy, fromPreviousCount)) {
            fromSnapshot.reasonCode = "SIGNAL_COUNT_RESTORE_FAILED";
            return false;
        }

        ExpertAdvisorMTF_3in3 *strategy = ExpertAdvisorMtf3In3Factory::create(
            context, false, Mtf3In3H1Policy::getW1ConfirmationMode(),
            Mtf3In3H1Policy::getDirectionAlignmentMode(),
            Mtf3In3H1Policy::getEma200ConfirmationMode(),
            fromDirectionCorrectionEnabled,
            fromH4MaxFibonacciExpansionPercent, fromH1MaxFibonacciExpansionPercent
        );
        if (strategy == NULL) {
            fromSnapshot.reasonCode = "STRATEGY_UNAVAILABLE";
            return false;
        }

        strategy.analyze(fromElliotAll, GetPointer(signalCount), 1);

        fromSnapshot.alertResult = strategy.getAlertResult();
        fromSnapshot.correctionTimeFrame = strategy.getCorrectionTimeFrame();
        ElliotAll *judgment = strategy.getJudgmentElliotAll();
        this.captureJudgmentPivot(judgment, fromSnapshot);

        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "DIRECTION_CORRECTION_ENABLED",
            IntegerToString((int)fromDirectionCorrectionEnabled));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "H4_MAX_FE_PERCENT",
            this.number(fromH4MaxFibonacciExpansionPercent));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "H1_MAX_FE_PERCENT",
            this.number(fromH1MaxFibonacciExpansionPercent));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "CORRECTION_TIME_FRAME",
            EnumToString(fromSnapshot.correctionTimeFrame));
        this.appendAnalysisSnapshot(fromSnapshot.analysisSnapshotText, "SELECTED", judgment);

        delete strategy;

        fromSnapshot.isJudge = fromSnapshot.alertResult.isJudge;
        fromSnapshot.signalCount = fromSnapshot.alertResult.signalCount;
        fromSnapshot.isEntryEvaluated = fromSnapshot.alertResult.isEntryEvaluated;
        fromSnapshot.isStrategyEntry = fromSnapshot.alertResult.isEntry;
        fromSnapshot.isSignalConsumed = fromSnapshot.isJudge && fromSnapshot.signalCount == 1;
        if (!fromSnapshot.isJudgmentAnalysisAvailable) {
            fromSnapshot.reasonCode = "JUDGMENT_ANALYSIS_UNAVAILABLE";
        } else if (!fromSnapshot.isJudge) {
            fromSnapshot.reasonCode = "JUDGE_REJECTED";
        } else if (fromSnapshot.signalCount > 1) {
            fromSnapshot.reasonCode = "SIGNAL_ALREADY_CONSUMED";
        } else if (!fromSnapshot.isStrategyEntry) {
            fromSnapshot.reasonCode = fromSnapshot.alertResult.entryResult;
        } else {
            fromSnapshot.reasonCode = "STRATEGY_ENTRY";
        }

        return true;
    }
};

#endif
