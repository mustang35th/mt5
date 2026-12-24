//+------------------------------------------------------------------+
//|                                     EaStrategyDecisionResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYDECISIONRESULT_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYDECISIONRESULT_MQH

/**
 * M5・M15・H1の判定結果を保存用スナップショットに反映する。
 * 採用分析がない場合の理由を、判定不成立やシグナル回数より優先する。
 */
class EaStrategyDecisionResult {
public:
    /**
     * 判定フラグとシグナル消費状態を揃え、共通の優先順で理由を決める。
     * @param fromAnalysisAvailable 採用分析を利用できる場合true
     * @param fromUnavailableReason 採用分析がない場合の個別の理由
     */
    template<typename Snapshot>
    static void apply(Snapshot &fromSnapshot, const bool fromAnalysisAvailable,
            const string fromUnavailableReason = "") {
        fromSnapshot.isJudge = fromSnapshot.alertResult.isJudge;
        fromSnapshot.signalCount = fromSnapshot.alertResult.signalCount;
        fromSnapshot.isEntryEvaluated = fromSnapshot.alertResult.isEntryEvaluated;
        fromSnapshot.isStrategyEntry = fromSnapshot.alertResult.isEntry;
        fromSnapshot.isSignalConsumed = fromSnapshot.isJudge && fromSnapshot.signalCount == 1;

        if (!fromAnalysisAvailable) {
            fromSnapshot.reasonCode = "JUDGMENT_ANALYSIS_UNAVAILABLE";
            if (fromUnavailableReason != "") {
                fromSnapshot.reasonCode = fromUnavailableReason;
            }
        } else if (!fromSnapshot.isJudge) {
            fromSnapshot.reasonCode = "JUDGE_REJECTED";
        } else if (fromSnapshot.signalCount > 1) {
            fromSnapshot.reasonCode = "SIGNAL_ALREADY_CONSUMED";
        } else if (!fromSnapshot.isStrategyEntry) {
            fromSnapshot.reasonCode = fromSnapshot.alertResult.entryResult;
        } else {
            fromSnapshot.reasonCode = "STRATEGY_ENTRY";
        }
    }
};

#endif // MSTNGEACOMMON_STRATEGY_EASTRATEGYDECISIONRESULT_MQH
