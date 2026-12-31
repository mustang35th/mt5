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
 * 統合EAで採用した方向補正・判定理由、通貨強弱、H1情報を記録する。
 */
class EaIndicatorResultRecorder {
public:
    /**
     * 第1補正足は各時間足の既存項目を維持し、採用した第2補正足と補正結果を追記する。
     * 補正後に別のEntry条件で不成立となった場合も補正自体はAPPLIEDとする。
     */
    static void recordCorrection(string &fromText, const ENUM_TIMEFRAMES fromFirst,
            ElliotAll *fromSelected, const string fromReason) {
        ENUM_TIMEFRAMES second = PERIOD_CURRENT;
        string status = "NONE";
        if (fromSelected == NULL) {
            status = "UNAVAILABLE";
            if (fromReason != "") {
                status = "REJECTED";
            }
        } else if (fromFirst != PERIOD_CURRENT) {
            status = "APPLIED";
            second = fromSelected.secondCorrectionTimeFrame;
        }

        EaTextUtil::appendField(fromText, "SECOND_CORRECTION_TIME_FRAME", EnumToString(second));
        EaTextUtil::appendField(fromText, "CORRECTION_STATUS", status);
        EaTextUtil::appendField(fromText, "CORRECTION_REASON", fromReason);
    }

    /**
     * 各時間足で確定した判定理由を変更せず、共通の診断項目を追記する。
     */
    template<typename Snapshot>
    static void recordJudgment(Snapshot &fromSnapshot, const Mtf3In3JudgeStep fromStep) {
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "JUDGE_STEP", EnumToString(fromStep));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "IS_ALERT",
            IntegerToString((int)fromSnapshot.alertResult.isAlert));
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "ENTRY_RESULT", fromSnapshot.alertResult.entryResult);
        EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "STRATEGY_REASON", fromSnapshot.reasonCode);
    }

    /**
     * M15・H1の通常版判定で使われた値を、採用分析の解放前に記録する。
     */
    template<typename Snapshot>
    static void recordIndicatorResult(Snapshot &fromSnapshot, ExpertAdvisorMTF_3in3 *fromStrategy,
            ElliotAll *fromSource, ElliotAll *fromSelected) {
        recordCorrection(fromSnapshot.analysisSnapshotText, fromStrategy.getCorrectionTimeFrame(),
            fromSelected, fromStrategy.getJudgmentAnalysisRejectReason());

        Mtf3In3JudgeStep step = fromStrategy.getJudgeStep();
        if (fromSnapshot.reasonCode == "JUDGE_REJECTED") {
            if (step != MTF3IN3_JUDGE_NOT_EVALUATED) {
                fromSnapshot.reasonCode = EnumToString(step);
            } else if (fromSource.isCurrencyStrengthEntryFilterEnabled) {
                fromSnapshot.reasonCode = "CURRENCY_STRENGTH_REJECTED";
            }
        }

        recordJudgment(fromSnapshot, step);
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
