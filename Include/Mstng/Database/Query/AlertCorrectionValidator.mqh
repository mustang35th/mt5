//+------------------------------------------------------------------+
//|                                     AlertCorrectionValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_CORRECTION_VALIDATOR_MQH
#define MSTNG_ALERT_CORRECTION_VALIDATOR_MQH

#include <Mstng\Database\Query\AlertAnalysisValidator.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * アラート一覧と詳細で補正対象を統一し、補正情報と採用分析の整合性を検証する。
 */
class AlertCorrectionValidator {
public:
    /**
     * 現在足ごとに許可した上位の片足かを確認する。
     */
    static bool isCorrectionTimeFrameValid(const int fromCurrentTimeFrame, const int fromCorrectionTimeFrame) {
        if (fromCurrentTimeFrame == PERIOD_H1 || fromCurrentTimeFrame == PERIOD_M15) {
            return fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4
                || (fromCurrentTimeFrame == PERIOD_M15 && fromCorrectionTimeFrame == PERIOD_H1);
        }

        return (fromCurrentTimeFrame == PERIOD_M5 || fromCurrentTimeFrame == PERIOD_M1)
            && (fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4 || fromCorrectionTimeFrame == PERIOD_H1
                || fromCorrectionTimeFrame == PERIOD_M15);
    }

    /**
     * 保存された補正情報と元分析を照合し、補正後の時間足を読み込む必要があるか判定する。
     */
    static bool shouldLoadCorrected(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        if (fromSnapshot.correctionStatus == "UNRECORDED" || fromSnapshot.correctionStatus == "INCOMPLETE") {
            return false;
        }

        if (!validateCorrection(fromSnapshot)) {
            fromSnapshot.correctionStatus = "INCOMPLETE";

            return false;
        }

        if (fromSnapshot.originalAvailable
                && !AlertAnalysisValidator::validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames,
                    fromSnapshot.originalPoints, fromSnapshot.alert.signalReferencePointTime,
                    fromSnapshot.correction.originalLc0, true, fromSnapshot.originalReason)) {
            fromSnapshot.originalAvailable = false;
            fromSnapshot.correctionStatus = "INCOMPLETE";
            fromSnapshot.correctionReason = "補正前: " + fromSnapshot.originalReason;

            return false;
        }

        return true;
    }

    /**
     * 補正なしの記録への混入と、補正ありの記録の採用内容を検証する。
     */
    static void validateSelection(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        if (fromSnapshot.correctionReason != "") {
            fromSnapshot.correctionStatus = "INCOMPLETE";

            return;
        }

        if (fromSnapshot.correctionStatus != "NONE") {
            validateComparison(fromSnapshot);

            return;
        }

        if (fromSnapshot.originalAvailable
                && fromSnapshot.originalTimeFrames[ArraySize(fromSnapshot.originalTimeFrames) - 1].latestElliotLabel
                    != fromSnapshot.correction.selectedCurrentElliotLabel) {
            fromSnapshot.correctionStatus = "INCOMPLETE";
            fromSnapshot.correctionReason = "採用した現在足の波動ラベルが元分析と一致しません。";
        } else if (ArraySize(fromSnapshot.correctedTimeFrames) > 0 || ArraySize(fromSnapshot.correctedPoints) > 0) {
            fromSnapshot.correctionStatus = "INCOMPLETE";
            fromSnapshot.correctionReason = "補正なしの記録に補正後の分析が混在しています。";
        }
    }

private:
    /**
     * 補正の状態・方向・SLと元Alertの対応を確認する。
     */
    static bool validateCorrection(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        ZigZagElliotAlertCorrectionEntity correction = fromSnapshot.correction;
        ZigZagElliotAlertEntity alert = fromSnapshot.alert;
        if ((correction.correctionStatus != "APPLIED" && correction.correctionStatus != "NONE")
                || correction.alertId != alert.id || correction.comparisonHash == ""
                || correction.originalAnalysisText == "" || correction.selectedAlertText == ""
                || correction.selectedWaveSummaryText == "" || correction.createdAt <= 0
                || correction.selectedCurrentElliotLabel != alert.currentElliotLabel
                || !AlertAnalysisValidator::samePrice(correction.referencePrice, alert.referencePrice)
                || !AlertAnalysisValidator::samePrice(correction.originalLc5, alert.stopLoss) || correction.selectedRiskPips < 0
                || correction.isSelectedStopLossAvailable != (int)(correction.referencePrice > 0 && correction.selectedStopLoss > 0)
                || (correction.isSelectedStopLossAvailable == 0 && correction.selectedRiskPips != 0)) {
            fromSnapshot.correctionReason = "元アラートと補正の状態・価格・波動情報が不整合です。";

            return false;
        }

        if (correction.correctionStatus == "NONE") {
            if (correction.selectedAnalysis != "ORIGINAL" || correction.correctionTimeFrame != 0
                    || correction.originalDirection != "" || correction.correctedDirection != ""
                    || correction.correctedReferencePointTime != 0 || correction.correctedAnalysisText != ""
                    || correction.correctedElliotCsvText != "" || correction.correctedLc0 != 0
                    || correction.correctedLc5 != 0 || correction.correctedLc10 != 0 || correction.correctedLc15 != 0
                    || correction.correctedLossCutDiffPips != 0 || correction.correctedLossCutDiffJpy != 0
                    || !AlertAnalysisValidator::samePrice(correction.selectedStopLoss, correction.originalLc5)
                    || !AlertAnalysisValidator::samePrice(correction.selectedRiskPips, alert.riskPips)) {
                fromSnapshot.correctionReason = "補正なしの記録に補正後の値が混在しています。";

                return false;
            }

            return true;
        }

        if (correction.selectedAnalysis != "CORRECTED"
                || !isCorrectionTimeFrameValid(alert.timeFrame, correction.correctionTimeFrame)
                || (correction.originalDirection != "BUY" && correction.originalDirection != "SELL")
                || correction.originalDirection == correction.correctedDirection || correction.correctedDirection != alert.side
                || !AlertAnalysisValidator::samePrice(correction.selectedStopLoss, correction.correctedLc5)
                || correction.correctedReferencePointTime <= 0 || correction.correctedAnalysisText == ""
                || correction.correctedElliotCsvText == "") {
            fromSnapshot.correctionReason = "補正した時間足・方向・採用損切りが不整合です。";

            return false;
        }

        return true;
    }

    /**
     * 元分析と補正分析を検証し、現在足ごとの指定片足だけの方向変更を確認する。
     */
    static void validateComparison(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        fromSnapshot.correctionStatus = "INCOMPLETE";

        if (!fromSnapshot.originalAvailable) {
            fromSnapshot.correctionReason = "補正前: " + fromSnapshot.originalReason;

            return;
        }

        string reason = "";
        if (!AlertAnalysisValidator::validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames, fromSnapshot.originalPoints,
                fromSnapshot.alert.signalReferencePointTime, fromSnapshot.correction.originalLc0, true, reason)) {
            fromSnapshot.originalAvailable = false;
            fromSnapshot.originalReason = reason;
            fromSnapshot.correctionReason = "補正前: " + reason;

            return;
        }

        if (!AlertAnalysisValidator::validateAnalysis(fromSnapshot.alert, fromSnapshot.correctedTimeFrames, fromSnapshot.correctedPoints,
                fromSnapshot.correction.correctedReferencePointTime, fromSnapshot.correction.correctedLc0, true, reason)) {
            fromSnapshot.correctionReason = "補正後: " + reason;

            return;
        }

        int frameCount = ArraySize(fromSnapshot.originalTimeFrames);
        for (int i = 0; i < frameCount; i++) {
            ZigZagElliotAlertTimeFrameEntity original = fromSnapshot.originalTimeFrames[i];
            ZigZagElliotAlertTimeFrameEntity corrected = fromSnapshot.correctedTimeFrames[i];
            bool valid = original.isBuy == corrected.isBuy;
            if (original.timeFrame == fromSnapshot.correction.correctionTimeFrame) {
                valid = original.buySellLabel == fromSnapshot.correction.originalDirection
                    && corrected.buySellLabel == fromSnapshot.correction.correctedDirection;
            } else if ((isCorrectionTimeFrameValid(fromSnapshot.alert.timeFrame, original.timeFrame)
                        && !(fromSnapshot.alert.timeFrame == PERIOD_M5 && original.timeFrame == PERIOD_D1))
                    || (fromSnapshot.alert.timeFrame == PERIOD_M1 && original.timeFrame == PERIOD_M5)
                    || (fromSnapshot.alert.timeFrame == PERIOD_M15 && original.timeFrame == PERIOD_H1)) {
                valid = valid && original.buySellLabel == fromSnapshot.alert.side;
            }
            if (!valid) {
                fromSnapshot.correctionReason = "指定した補正足以外にも方向変更があります。";

                return;
            }
        }

        if (fromSnapshot.correctedTimeFrames[frameCount - 1].latestElliotLabel != fromSnapshot.correction.selectedCurrentElliotLabel) {
            fromSnapshot.correctionReason = "採用した現在足の波動ラベルが一致しません。";

            return;
        }

        fromSnapshot.correctionStatus = "APPLIED";
    }
};

#endif // MSTNG_ALERT_CORRECTION_VALIDATOR_MQH
