//+------------------------------------------------------------------+
//|                                    EaStrategySnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYSNAPSHOTBUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWaveCalculator.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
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
            EaTextUtil::appendField(fromText, prefix + "_DIRECTION", EaStrategySource::direction(elliot.isBuy));
            EaTextUtil::appendField(fromText, prefix + "_WAVE_DIRECTION", EaStrategySource::direction(elliot.isUptrend()));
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

    /**
     * 採用分析のH1親区間と最新副次波を分け、実際に比較した閾値を判定時のまま保存する。
     * 初回シグナル未成立時は統計を再取得せず、波動情報だけを残す。
     */
    void appendH1Snapshot(string &fromText, Elliot *fromH1, const bool fromEvaluated,
            const H1RangeWarning &fromRange) {
        string status = "NOT_EVALUATED";
        if (fromEvaluated) {
            status = "OFF";
            if (fromRange.enabled) {
                status = fromRange.status;
            }
        }

        EaTextUtil::appendField(fromText, "H1_RANGE_STATUS", status);
        if (fromEvaluated && fromRange.enabled) {
            string threshold = "UNAVAILABLE";
            if (fromRange.threshold > 0.0 && fromRange.sampleCount > 0) {
                threshold = this.number(fromRange.threshold);
            }

            EaTextUtil::appendField(fromText, "H1_RANGE_THRESHOLD_PIPS", threshold);
            EaTextUtil::appendField(fromText, "H1_RANGE_SAMPLE_COUNT", IntegerToString(fromRange.sampleCount));
            EaTextUtil::appendField(fromText, "H1_RANGE_STATISTICS_PERIOD", fromRange.statisticsPeriod);
        }

        ZigZagPoint *latest = fromH1.getLatestPoint();
        EaTextUtil::appendField(fromText, "H1_PARENT_INDEX", IntegerToString(latest.elliotIndex));
        EaTextUtil::appendField(fromText, "H1_PARENT_LABEL", latest.elliotLabel);
        string parentPips = "UNAVAILABLE";
        int direction = 0;
        if (fromRange.hasPips && fromRange.parentWaveIndex == latest.elliotIndex) {
            parentPips = this.number(fromRange.pips);
            direction = fromRange.waveDirection;
        } else {
            // 未評価・制限対象外でも、同一番号の親区間を取得できれば記録する。
            ElliotParentWaveData parent;
            ElliotParentWaveCalculator::fill(fromH1.getLatestWave(), parent);
            if (parent.hasParentWave) {
                parentPips = this.number(parent.parentPipsDiff);
                if (parent.parentIsUptrend == 1) {
                    direction = 1;
                } else if (parent.parentIsUptrend == 0) {
                    direction = -1;
                }
            }
        }

        EaTextUtil::appendField(fromText, "H1_PARENT_DIRECTION", IntegerToString(direction));
        EaTextUtil::appendField(fromText, "H1_PARENT_PIPS", parentPips);
        bool hasSubwave = latest.subElliotIndex != 0 || latest.subElliotLabel != "";
        EaTextUtil::appendField(fromText, "H1_HAS_SUBWAVE", IntegerToString((int)hasSubwave));
        if (hasSubwave) {
            EaTextUtil::appendField(fromText, "H1_SUB_INDEX", IntegerToString(latest.subElliotIndex));
            EaTextUtil::appendField(fromText, "H1_SUB_LABEL", latest.subElliotLabel);
            EaTextUtil::appendField(fromText, "H1_SUB_PIPS", this.number(latest.pipsDiff));
        }
    }

    /**
     * 今回の判定に使用した順位・増減・参照元を診断値として保存する。
     */
    void appendCurrencyStrengthSnapshot(string &fromText, ElliotAll *fromElliotAll) {
        CurrencyStrengthExecutionInfo strength = fromElliotAll.currencyStrengthExecutionInfo;
        EaTextUtil::appendField(fromText, "STRENGTH_ENABLED",
            IntegerToString((int)fromElliotAll.isCurrencyStrengthEntryFilterEnabled));
        EaTextUtil::appendField(fromText, "STRENGTH_STATUS", IntegerToString((int)strength.status));
        EaTextUtil::appendField(fromText, "STRENGTH_TARGET", IntegerToString(strength.targetM5BarTime));
        EaTextUtil::appendField(fromText, "STRENGTH_SOURCE", strength.sourceMode);
        EaTextUtil::appendField(fromText, "STRENGTH_FILE", strength.sourceFileName);
        EaTextUtil::appendField(fromText, "STRENGTH_VERSION", strength.calculationVersion);
        EaTextUtil::appendField(fromText, "STRENGTH_RUN", IntegerToString(strength.pairRankInfo.runId));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_BASE",
            IntegerToString(strength.pairRankInfo.baseLongMediumTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_QUOTE",
            IntegerToString(strength.pairRankInfo.quoteLongMediumTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_MEDIUM_SHORT_BASE",
            IntegerToString(strength.pairRankInfo.baseMediumShortTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_MEDIUM_SHORT_QUOTE",
            IntegerToString(strength.pairRankInfo.quoteMediumShortTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_ENABLED",
            IntegerToString((int)strength.longMediumGapDirectionFilterEnabled));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_DIRECTION",
            IntegerToString(strength.longMediumGapDirection.direction));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_CHANGE_TIME",
            IntegerToString(strength.longMediumGapDirection.directionChangedAt));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_BEFORE",
            IntegerToString(strength.longMediumGapDirection.lastChangeBeforeGap));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_AFTER",
            IntegerToString(strength.longMediumGapDirection.lastChangeAfterGap));
    }

    /**
     * M15・H1の通常版判定で使われた値を、採用分析の解放前に記録する。
     */
    template<typename Snapshot>
    void recordIndicatorResult(Snapshot &fromSnapshot, ExpertAdvisorMTF_3in3 *fromStrategy,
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
        this.appendCurrencyStrengthSnapshot(fromSnapshot.analysisSnapshotText, fromSource);
        if (fromSelected == NULL) {
            return;
        }

        Elliot *h1 = fromSelected.getElliot(PERIOD_H1);
        if (h1 != NULL && h1.getLatestPoint() != NULL) {
            H1RangeWarning range = fromStrategy.getEntryH1Range();
            this.appendH1Snapshot(fromSnapshot.analysisSnapshotText, h1, fromSnapshot.isEntryEvaluated, range);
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
