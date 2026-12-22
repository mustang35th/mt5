//+------------------------------------------------------------------+
//|                                    EaStrategySnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaStrategySnapshot.mqh>

/**
 * M5・M15 EAの判定前に元分析の回数キーと価格を固定し、採用分析のSL基準点を別に記録する。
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
        }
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

        ZigZagPoint *pivot = fromElliotAll.elliotCurrent.getLatestPoint2();
        if (pivot == NULL || pivot.barTime <= 0) {
            return false;
        }

        if (!MathIsValidNumber(fromElliotAll.todayRate.spread)
                || fromElliotAll.todayRate.spread < 0.0
                || !MathIsValidNumber(fromElliotAll.todayRate.bid)
                || !MathIsValidNumber(fromElliotAll.todayRate.ask)
                || fromElliotAll.todayRate.bid <= 0.0
                || fromElliotAll.todayRate.ask < fromElliotAll.todayRate.bid
                || fromElliotAll.todayRate.ask == EMPTY_VALUE) {
            fromSnapshot.reasonCode = "PRICE_UNAVAILABLE";

            return false;
        }

        fromSnapshot.isBuy = fromElliotAll.elliotCurrent.isBuy;
        fromSnapshot.signalSide = this.direction(fromSnapshot.isBuy);
        fromSnapshot.signalReferenceTime = pivot.barTime;
        fromSnapshot.signalReferencePrice = pivot.rate;
        fromSnapshot.signalReferenceIsHigh = pivot.isPeak;
        fromSnapshot.spreadPips = fromElliotAll.todayRate.spread;
        fromSnapshot.bid = fromElliotAll.todayRate.bid;
        fromSnapshot.ask = fromElliotAll.todayRate.ask;

        fromSnapshot.analysisSnapshotText = fromVersion;
        this.appendAnalysisSnapshot(fromSnapshot.analysisSnapshotText, "SOURCE", fromElliotAll);
        fromSnapshot.reasonCode = "NOT_EVALUATED";

        return true;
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
            ZigZagPoint *latest = elliot.getLatestPoint();
            string prefix = fromPrefix + "_" + EnumToString(this.timeFrames[i]);
            EaTextUtil::appendField(fromText, prefix + "_DIRECTION", this.direction(elliot.isBuy));
            EaTextUtil::appendField(fromText, prefix + "_WAVE_DIRECTION", this.direction(elliot.isUptrend()));
            EaTextUtil::appendField(fromText, prefix + "_EMA200", elliot.oscillator.ema200.getBuySellLabel());
            EaTextUtil::appendField(fromText, prefix + "_GMMA_TREND", IntegerToString(elliot.oscillator.gmmaTrendCount));
            EaTextUtil::appendField(fromText, prefix + "_GMMA_CROSS", IntegerToString(elliot.oscillator.gmmaCrossCount));
            EaTextUtil::appendField(fromText, prefix + "_ELLIOT_LABEL", elliot.getLatestPointElliotLabel());
            EaTextUtil::appendField(fromText, prefix + "_ORIGINAL_ELLIOT_INDEX", IntegerToString(latest.orgElliotIndex));
            EaTextUtil::appendField(fromText, prefix + "_ORIGINAL_ELLIOT_LABEL", latest.orgElliotLabel);
            EaTextUtil::appendField(fromText, prefix + "_FE_PERCENT", this.number(latest.fibonacciExpansionPercent));
            EaTextUtil::appendField(fromText, prefix + "_LATEST_TIME", IntegerToString(latest.barTime));
            EaTextUtil::appendField(fromText, prefix + "_LATEST_ADDED", IntegerToString((int)latest.isAddedPoint));

            ZigZagPoint *pivot = elliot.getLatestPoint2();
            if (pivot != NULL) {
                EaTextUtil::appendField(fromText, prefix + "_PIVOT_TIME", IntegerToString(pivot.barTime));
                EaTextUtil::appendField(fromText, prefix + "_PIVOT_PRICE", this.number(pivot.rate));
                EaTextUtil::appendField(fromText, prefix + "_PIVOT_HIGH", IntegerToString((int)pivot.isPeak));
            }
        }
    }

    /**
     * 数値未取得を有限値と区別して記録する。
     */
    string number(const double fromValue) {
        if (!MathIsValidNumber(fromValue) || fromValue == EMPTY_VALUE) {
            return "UNAVAILABLE";
        }

        return DoubleToString(fromValue, 8);
    }

private:
    /**
     * 方向を監査用文字列へ変換する。
     */
    string direction(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }

    /** 元分析と採用分析に要求する基準足。 */
    ENUM_TIMEFRAMES anchorTimeFrame;

    /** 分析結果の確認と保存に使用する時間足。 */
    ENUM_TIMEFRAMES timeFrames[7];

    /** M15は6足、M5は7足。 */
    int timeFrameCount;
};

#endif
