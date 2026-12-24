//+------------------------------------------------------------------+
//|                                       AlertAnalysisValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_ANALYSIS_VALIDATOR_MQH
#define MSTNG_ALERT_ANALYSIS_VALIDATOR_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertPointEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertTimeFrameEntity.mqh>

/**
 * 保存された時間足・波動ポイント・損切り基準点の対応を検証する。
 */
class AlertAnalysisValidator {
public:
    /**
     * M1は8足、M5は7足、M15は6足、H1は5足の所属・最新点・SL基準点を検証する。
     */
    static bool validateAnalysis(ZigZagElliotAlertEntity &fromAlert,
            ZigZagElliotAlertTimeFrameEntity &fromTimeFrames[], ZigZagElliotAlertPointEntity &fromPoints[],
            const datetime fromReferenceTime, const double fromReferenceRate,
            const bool fromCheckReferenceRate, string &fromReason) {
        int frames[] = {49153, 32769, 16408, 16388, 16385, 15, 5, 1};
        string labels[] = {"MN1", "W1", "D1", "H4", "H1", "M15", "M5", "M1"};
        int frameCount = 7;
        if (fromAlert.timeFrame == PERIOD_M1) {
            frameCount = 8;
        }
        if (fromAlert.timeFrame == PERIOD_M15) {
            frameCount = 6;
        }
        if (fromAlert.timeFrame == PERIOD_H1) {
            frameCount = 5;
        }

        if (ArraySize(fromTimeFrames) != frameCount) {
            fromReason = "MN1から現在足までの時間足が揃っていません。";

            return false;
        }

        int pointIndex = 0;
        int references = 0;
        for (int i = 0; i < frameCount; i++) {
            ZigZagElliotAlertTimeFrameEntity frame = fromTimeFrames[i];
            string direction = "SELL";
            if (frame.isBuy == 1) {
                direction = "BUY";
            }
            if (frame.id <= 0 || frame.alertId != fromAlert.id || frame.timeFrame != frames[i]
                    || frame.timeFrameText != labels[i] || frame.timeFrameOrder != i
                    || frame.isCurrentTimeFrame != (int)(i == frameCount - 1) || frame.buySellLabel != direction
                    || (i == frameCount - 1 && direction != fromAlert.side) || frame.pointCount <= 0) {
                fromReason = "時間足の識別子・方向・ポイント数が不整合です。";

                return false;
            }

            for (int j = 0; j < i; j++) {
                if (frame.id == fromTimeFrames[j].id) {
                    fromReason = "時間足の識別子が重複しています。";

                    return false;
                }
            }

            int latestCount = 0;
            for (int j = 0; j < frame.pointCount; j++) {
                if (pointIndex >= ArraySize(fromPoints)) {
                    fromReason = "波動ポイントが不足しています。";

                    return false;
                }

                ZigZagElliotAlertPointEntity point = fromPoints[pointIndex];
                if (point.id <= 0 || point.alertTimeFrameId != frame.id || point.timeFrame != frame.timeFrame
                        || point.pointOrder != j || point.barTime <= 0 || point.rate <= 0) {
                    fromReason = "波動ポイントの所属・順序・日時・価格が不整合です。";

                    return false;
                }

                for (int k = 0; k < pointIndex; k++) {
                    if (point.id == fromPoints[k].id) {
                        fromReason = "波動ポイントの識別子が重複しています。";

                        return false;
                    }
                }

                if (point.isLatest == 1) {
                    latestCount++;
                    if (j != frame.pointCount - 1 || point.elliotIndex != frame.latestElliotIndex
                            || point.elliotLabel != frame.latestElliotLabel
                            || point.subElliotIndex != frame.latestSubElliotIndex
                            || point.subElliotLabel != frame.latestSubElliotLabel) {
                        fromReason = "最新ポイントと時間足の波動情報が一致しません。";

                        return false;
                    }
                }

                if (point.isSignalReference == 1) {
                    references++;
                    if (i != frameCount - 1 || point.barTime != fromReferenceTime
                            || (fromCheckReferenceRate && !samePrice(point.rate, fromReferenceRate))) {
                        fromReason = "損切り基準ポイントが保存値と一致しません。";

                        return false;
                    }
                }

                pointIndex++;
            }

            if (latestCount != 1) {
                fromReason = "最新ポイントを一意に特定できません。";

                return false;
            }
        }

        if (pointIndex != ArraySize(fromPoints) || references != 1) {
            fromReason = "波動ポイント件数または損切り基準点の数が不整合です。";

            return false;
        }

        return true;
    }

    /**
     * 保存価格を倍精度の誤差範囲で比較する。
     */
    static bool samePrice(const double fromLeft, const double fromRight) {
        return MathAbs(fromLeft - fromRight) <= MathMax(1.0e-10, MathMax(MathAbs(fromLeft), MathAbs(fromRight)) * 1.0e-12);
    }
};

#endif // MSTNG_ALERT_ANALYSIS_VALIDATOR_MQH
