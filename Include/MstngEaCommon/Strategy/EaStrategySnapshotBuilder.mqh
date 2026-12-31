//+------------------------------------------------------------------+
//|                                    EaStrategySnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaAnalysisSnapshotBuilder.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionValidator.mqh>
#include <MstngEaCommon\Strategy\EaStrategySnapshot.mqh>
#include <MstngEaCommon\Strategy\EaStrategySource.mqh>

/**
 * 時間足別EAの判定前に元分析の回数キーと価格を固定し、採用分析のSL基準点を別に記録する。
 * 診断文字列は元分析と採用分析で同一の時間足順を使う。
 */
class EaStrategySnapshotBuilder {
protected:
    /**
     * 保存形式に合わせ、MN1から各EAの基準足までの順序を固定する。
     */
    EaStrategySnapshotBuilder(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.anchorTimeFrame = fromTimeFrame;
        this.timeFrames[0] = PERIOD_MN1;
        this.timeFrames[1] = PERIOD_W1;
        this.timeFrames[2] = PERIOD_D1;
        this.timeFrames[3] = PERIOD_H4;
        this.timeFrames[4] = PERIOD_H1;
        this.timeFrames[5] = PERIOD_M15;
        this.timeFrames[6] = PERIOD_M5;
        this.timeFrameCount = ArraySize(this.timeFrames);
        if (fromTimeFrame == PERIOD_M15) {
            this.timeFrameCount--;
        } else if (fromTimeFrame == PERIOD_H1) {
            this.timeFrameCount -= 2;
        }
    }

    /**
     * 回数、比較用M5の順位差、元分析の順に検証し、最初の不成立理由を残す。
     * H1だけは準備時に記録した基準点の時刻と方向で照合する。
     */
    template<typename Snapshot>
    bool validateDecision(ElliotAll *fromElliotAll, const int fromPreviousCount,
            Snapshot &fromSnapshot, const int fromMinimumRankDifference = 1) {
        if (!EaStrategyDecisionValidator::validateCount(fromPreviousCount, fromSnapshot)) {
            return false;
        }

        if (this.anchorTimeFrame == PERIOD_M5 && (fromMinimumRankDifference < 1 || fromMinimumRankDifference > 7)) {
            fromSnapshot.reasonCode = "RANK_DIFFERENCE_INVALID";

            return false;
        }

        bool analysisAvailable;
        if (this.anchorTimeFrame == PERIOD_H1) {
            analysisAvailable = fromElliotAll != NULL && fromElliotAll.isAnalysisSucceeded
                && fromElliotAll.elliotCurrent != NULL;
        } else {
            analysisAvailable = this.isAnalysisAvailable(fromElliotAll);
        }

        return EaStrategyDecisionValidator::validateSnapshot(
            fromElliotAll, fromSnapshot, this.anchorTimeFrame, analysisAvailable);
    }

    /**
     * Judgeを実行せず、元の基準足の第2ポイントと気配を保存する。
     *
     * @param fromVersion 各EAの分析記録の形式識別子。
     * @return 判定を開始できる場合true。
     */
    bool prepareSource(ElliotAll *fromElliotAll, const datetime fromBarTime,
            EaStrategySnapshot &fromSnapshot, const string fromVersion) {
        fromSnapshot.reset();
        fromSnapshot.barTime = fromBarTime;
        fromSnapshot.evaluatedTime = TimeCurrent();
        fromSnapshot.reasonCode = "ANALYSIS_UNAVAILABLE";

        if (!this.isAnalysisAvailable(fromElliotAll) || fromBarTime <= 0) {
            return false;
        }

        if (!EaStrategySource::capture(fromElliotAll, fromElliotAll.elliotCurrent, fromSnapshot)) {
            return false;
        }

        fromSnapshot.analysisSnapshotText = fromVersion;
        this.appendAnalysisSnapshot(fromSnapshot.analysisSnapshotText, "SOURCE", fromElliotAll);
        fromSnapshot.reasonCode = "NOT_EVALUATED";

        return true;
    }

    /**
     * 分足EAの補正時間足とSL基準点を、同じ採用分析から取得する。
     */
    ElliotAll *captureJudgment(ExpertAdvisorMTF_3in3 *fromStrategy, EaStrategySnapshot &fromSnapshot) {
        fromSnapshot.correctionTimeFrame = fromStrategy.getCorrectionTimeFrame();
        ElliotAll *judgment = fromStrategy.getJudgmentElliotAll();
        this.captureJudgmentPivot(judgment, fromSnapshot);

        return judgment;
    }

    /**
     * 採用分析の記録順を全時間足で統一する。
     */
    void appendJudgment(string &fromText, const ENUM_TIMEFRAMES fromCorrection, ElliotAll *fromSelected) {
        EaTextUtil::appendField(fromText, "CORRECTION_TIME_FRAME", EnumToString(fromCorrection));
        this.appendAnalysisSnapshot(fromText, "SELECTED", fromSelected);
    }

    /**
     * 補正採用時も元の回数キーを維持し、SL用の第2ポイントだけを別に保持する。
     */
    void captureJudgmentPivot(ElliotAll *fromJudgment, EaStrategySnapshot &fromSnapshot) {
        fromSnapshot.isJudgmentAnalysisAvailable = this.isAnalysisAvailable(fromJudgment);
        if (fromSnapshot.isJudgmentAnalysisAvailable) {
            ZigZagPoint *selectedPivot = fromJudgment.elliotCurrent.getLatestPoint2();
            if (selectedPivot != NULL) {
                fromSnapshot.initialStopLossPivotTime = selectedPivot.barTime;
                fromSnapshot.initialStopLossPivotPrice = selectedPivot.rate;
                fromSnapshot.initialStopLossPivotIsHigh = selectedPivot.isPeak;
            }
        }
    }

    /**
     * 共通戦略の情報生成が参照するMN1から基準足までの最新点を確認する。
     */
    bool isAnalysisAvailable(ElliotAll *fromElliotAll) {
        if (fromElliotAll == NULL || !fromElliotAll.isAnalysisSucceeded
                || fromElliotAll.marketContext.timeFrame != this.anchorTimeFrame
                || fromElliotAll.elliotCurrent == NULL
                || fromElliotAll.elliotCurrent != fromElliotAll.getElliot(this.anchorTimeFrame)) {
            return false;
        }

        for (int i = 0; i < this.timeFrameCount; i++) {
            Elliot *elliot = fromElliotAll.getElliot(this.timeFrames[i]);
            if (elliot == NULL || elliot.getLatestPoint() == NULL) {
                return false;
            }
        }

        return true;
    }

    /**
     * 採用前後の実値を保存する。判定条件はここで再実装しない。
     */
    void appendAnalysisSnapshot(string &fromText, const string fromPrefix, ElliotAll *fromElliotAll) {
        bool available = this.isAnalysisAvailable(fromElliotAll);
        EaTextUtil::appendField(fromText, fromPrefix + "_AVAILABLE", IntegerToString((int)available));
        if (!available) {
            return;
        }

        for (int i = 0; i < this.timeFrameCount; i++) {
            Elliot *elliot = fromElliotAll.getElliot(this.timeFrames[i]);
            EaAnalysisSnapshotBuilder::appendFrame(fromText, fromPrefix, this.timeFrames[i], elliot);
        }
    }

private:
    /** 元分析と採用分析に要求する基準足。 */
    ENUM_TIMEFRAMES anchorTimeFrame;

    /** 分析結果の確認と保存に使用する時間足。 */
    ENUM_TIMEFRAMES timeFrames[7];

    /** M15は6足、M5は7足。 */
    int timeFrameCount;
};

#endif
