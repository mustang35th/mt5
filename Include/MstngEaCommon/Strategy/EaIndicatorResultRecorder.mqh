//+------------------------------------------------------------------+
//|                                    EaIndicatorResultRecorder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_INDICATOR_RESULT_RECORDER_MQH
#define MSTNG_EA_INDICATOR_RESULT_RECORDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaH1RangeSnapshotBuilder.mqh>
#include <MstngEaCommon\Strategy\EaStrengthSnapshotBuilder.mqh>

/**
 * 統合EAのM15・H1で採用した判定理由、通貨強弱、H1情報を記録する。
 */
class EaIndicatorResultRecorder {
public:
    /**
     * M15・H1の通常版判定で使われた値を、採用分析の解放前に記録する。
     */
    template<typename Snapshot>
    static void recordIndicatorResult(Snapshot &fromSnapshot, ExpertAdvisorMTF_3in3 *fromStrategy,
            ElliotAll *fromSource, ElliotAll *fromSelected) {
        Mtf3In3JudgeStep step = fromStrategy.getJudgeStep();
        if (fromSnapshot.reasonCode == "JUDGE_REJECTED") {
            if (step != MTF3IN3_JUDGE_NOT_EVALUATED) {
                fromSnapshot.reasonCode = EnumToString(step);
            } else if (fromSource.isCurrencyStrengthEntryFilterEnabled) {
                fromSnapshot.reasonCode = "CURRENCY_STRENGTH_REJECTED";
            }
        }

        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "JUDGE_STEP", EnumToString(step));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "IS_ALERT",
            IntegerToString((int)fromSnapshot.alertResult.isAlert));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "ENTRY_RESULT", fromSnapshot.alertResult.entryResult);
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "STRATEGY_REASON", fromSnapshot.reasonCode);
        EaStrengthSnapshotBuilder::appendCurrencyStrengthSnapshot(fromSnapshot.analysisSnapshotText, fromSource);
        if (fromSelected == NULL) {
            return;
        }

        Elliot *h1 = fromSelected.getElliot(PERIOD_H1);
        if (h1 != NULL && h1.getLatestPoint() != NULL) {
            H1RangeWarning range = fromStrategy.getEntryH1Range();
            EaH1RangeSnapshotBuilder::appendH1Snapshot(fromSnapshot.analysisSnapshotText, h1, fromSnapshot.isEntryEvaluated, range);
        }
    }
};

#endif // MSTNG_EA_INDICATOR_RESULT_RECORDER_MQH
