//+------------------------------------------------------------------+
//|                                         H1EaStrategyDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_STRATEGY_DECISION_MQH
#define MSTNGH1EA_STRATEGY_DECISION_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1EntryWaveDecision.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#include <MstngEaCommon\Strategy\EaIndicatorPolicy.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionResult.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionValidator.mqh>
#include <MstngEaCommon\Strategy\EaStrategyEvaluator.mqh>
#include <MstngEaCommon\Strategy\EaStrategySnapshotBuilder.mqh>
#include <MstngEaCommon\Strategy\EaStrategySource.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategySnapshot.mqh>

/**
 * 通常版H1初期設定の戦略を、DBから復元した回数で評価する。
 * 分析データを変更せず、発注、通知、描画、CSV保存は行わない。
 */
class H1EaStrategyDecision : public EaStrategySnapshotBuilder {
public:
    /**
     * 単体版は従来条件を維持し、統合EAのENTRYだけで通常版判定を使う。
     */
    H1EaStrategyDecision(const bool fromUseIndicator = false, const bool fromCorrection = true)
        : EaStrategySnapshotBuilder(PERIOD_H1) {
        this.useIndicator = fromUseIndicator;
        this.directionCorrectionEnabled = fromCorrection;
    }

    /**
     * Judgeを実行せず分析値とシグナル識別キーを取り出す。
     *
     * @param fromElliotAll MN1からH1までの分析結果。
     * @param fromH1BarTime 評価対象H1バー。
     * @param fromSnapshot スナップショットの格納先。
     * @return 必要な分析値とキーを取得できた場合true。
     */
    bool prepare(
        ElliotAll *fromElliotAll,
        const datetime fromH1BarTime,
        H1EaStrategySnapshot &fromSnapshot
    ) {
        fromSnapshot.reset();
        fromSnapshot.h1BarTime = fromH1BarTime;
        fromSnapshot.evaluatedTime = TimeCurrent();
        fromSnapshot.reasonCode = "ANALYSIS_UNAVAILABLE";

        if (fromElliotAll == NULL || !fromElliotAll.isAnalysisSucceeded
                || fromH1BarTime <= 0
                || fromElliotAll.marketContext.timeFrame != PERIOD_H1) {
            return false;
        }

        Elliot *elliotMn1 = fromElliotAll.getElliot(PERIOD_MN1);
        Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
        Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
        Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);

        if (elliotMn1 == NULL || elliotW1 == NULL || elliotD1 == NULL
                || elliotH4 == NULL || elliotH1 == NULL
                || fromElliotAll.elliotCurrent != elliotH1) {
            return false;
        }

        // 基底戦略の情報生成は全時間足の最新点を参照する。
        if (elliotMn1.getLatestPoint() == NULL
                || elliotW1.getLatestPoint() == NULL
                || elliotD1.getLatestPoint() == NULL
                || elliotH4.getLatestPoint() == NULL) {
            return false;
        }

        ZigZagPoint *latest = elliotH1.getLatestPoint();
        if (latest == NULL || !EaStrategySource::capture(fromElliotAll, elliotH1, fromSnapshot)) {
            return false;
        }

        fromSnapshot.mn1Direction = EaStrategySource::direction(elliotMn1.isBuy);
        fromSnapshot.w1Direction = EaStrategySource::direction(elliotW1.isBuy);
        fromSnapshot.d1Direction = EaStrategySource::direction(elliotD1.isBuy);
        fromSnapshot.h4Direction = EaStrategySource::direction(elliotH4.isBuy);
        fromSnapshot.h1Direction = EaStrategySource::direction(elliotH1.isBuy);
        fromSnapshot.w1Ema200Direction = elliotW1.oscillator.ema200.getBuySellLabel();
        fromSnapshot.d1Ema200Direction = elliotD1.oscillator.ema200.getBuySellLabel();
        fromSnapshot.h4Ema200Direction = elliotH4.oscillator.ema200.getBuySellLabel();
        fromSnapshot.h1Ema200Direction = elliotH1.oscillator.ema200.getBuySellLabel();
        fromSnapshot.h1GmmaTrendCount = elliotH1.oscillator.gmmaTrendCount;
        fromSnapshot.h1GmmaCrossCount = elliotH1.oscillator.gmmaCrossCount;
        fromSnapshot.h1ElliotLabel = elliotH1.getLatestPointElliotLabel();
        fromSnapshot.h4ElliotLabel = elliotH4.getLatestPointElliotLabel();
        fromSnapshot.h1WaveDirection = EaStrategySource::direction(elliotH1.isUptrend());

        // 診断値だけを先に取り出す。Judge回数と詳細Entry実行順は変更しない。
        if (this.useIndicator) {
            fromSnapshot.reasonCode = "NOT_EVALUATED";

            return true;
        }

        H1EntryWaveDecision waveDecision;
        H1EntryWaveResult waveResult;
        fromSnapshot.isH1WaveAccepted = waveDecision.evaluate(
            elliotH1, PERIOD_H1, "ELLIOT_LABEL_REJECTED",
            "ELLIOT_LABEL_REJECTED", "H1_WAVE3_SUB_ELLIOT_PRESENT_REJECTED",
            waveResult
        );
        fromSnapshot.isH4WaveAccepted = waveDecision.evaluate(
            elliotH4, PERIOD_H4, "H4_ELLIOT_UNAVAILABLE",
            "H4_ELLIOT_LABEL_REJECTED", "H4_WAVE3_SUB_ELLIOT_PRESENT_REJECTED",
            waveResult
        );

        H1DirectionAlignmentDecision alignmentDecision;
        H1DirectionAlignmentResult alignmentResult;
        fromSnapshot.isH1DirectionAlignmentPassed = alignmentDecision.evaluate(
            Mtf3In3H1Policy::getDirectionAlignmentMode(),
            fromElliotAll, alignmentResult
        );

        H1Ema200ConfirmationDecision ema200Decision;
        fromSnapshot.isEma200ConfirmationPassed = ema200Decision.evaluate(
            Mtf3In3H1Policy::getEma200ConfirmationMode(),
            fromSnapshot.isBuy, elliotH1, elliotH4, elliotD1
        );

        fromSnapshot.analysisSnapshotText = StringFormat(
            "MN1=%s|W1=%s|D1=%s|H4=%s|H1=%s|W1_EMA200=%s|D1_EMA200=%s|H4_EMA200=%s|H1_EMA200=%s|H1_GT=%d|H1_GC=%d|H1_WAVE=%s|H4_WAVE=%s|DIRECTION_STATE=%s|EMA200_MATCHED=%d",
            fromSnapshot.mn1Direction, fromSnapshot.w1Direction,
            fromSnapshot.d1Direction, fromSnapshot.h4Direction,
            fromSnapshot.h1Direction, fromSnapshot.w1Ema200Direction,
            fromSnapshot.d1Ema200Direction,
            fromSnapshot.h4Ema200Direction, fromSnapshot.h1Ema200Direction,
            fromSnapshot.h1GmmaTrendCount, fromSnapshot.h1GmmaCrossCount,
            fromSnapshot.h1ElliotLabel, fromSnapshot.h4ElliotLabel,
            alignmentResult.state, (int)fromSnapshot.isEma200ConfirmationPassed
        );
        fromSnapshot.reasonCode = "NOT_EVALUATED";

        return true;
    }

    /**
     * 保存済み回数を復元し、既存のJudge→加算→初回Entryを1回実行する。
     *
     * @param fromElliotAll prepareで使用した分析結果。
     * @param fromPreviousCount このキーの保存済みJudge回数。
     * @param fromSnapshot prepareで作成したスナップショット。
     * @return 戦略評価に成功した場合true。Judge NGも成功。
     */
    bool evaluate(
        ElliotAll *fromElliotAll,
        const int fromPreviousCount,
        H1EaStrategySnapshot &fromSnapshot
    ) {
        if (!EaStrategyDecisionValidator::validateCount(fromPreviousCount, fromSnapshot)) {
            return false;
        }

        bool analysisAvailable = fromElliotAll != NULL && fromElliotAll.isAnalysisSucceeded
                && fromElliotAll.elliotCurrent != NULL;
        if (!EaStrategyDecisionValidator::validateSnapshot(
                fromElliotAll, fromSnapshot, PERIOD_H1, analysisAvailable)) {
            return false;
        }

        MarketContext context = fromElliotAll.marketContext;
        SignalCount signalCount(context);
        if (!EaStrategyDecisionValidator::restoreSignalCount(signalCount, fromPreviousCount, fromSnapshot)) {
            return false;
        }

        ExpertAdvisorMTF_3in3 *strategy = NULL;
        if (this.useIndicator) {
            strategy = EaIndicatorPolicy::create(context, this.directionCorrectionEnabled,
                fromElliotAll.isCurrencyStrengthEntryFilterEnabled);
        } else {
            strategy = ExpertAdvisorMtf3In3Factory::create(
                context, false, Mtf3In3H1Policy::getW1ConfirmationMode(),
                Mtf3In3H1Policy::getDirectionAlignmentMode(),
                Mtf3In3H1Policy::getEma200ConfirmationMode()
            );
        }

        EaStrategyEvaluator evaluator(strategy);
        if (!evaluator.analyze(fromElliotAll, signalCount, fromSnapshot)) {
            return false;
        }

        if (this.useIndicator) {
            ElliotAll *selected = strategy.getJudgmentElliotAll();
            EaStrategyDecisionResult::apply(fromSnapshot, selected != NULL, strategy.getJudgmentAnalysisRejectReason());
            fromSnapshot.isH1WaveAccepted = fromSnapshot.alertResult.isEntryWave;
            fromSnapshot.isH4WaveAccepted = false;
            fromSnapshot.isH1DirectionAlignmentPassed = fromSnapshot.alertResult.isH1DirectionAlignmentAvailable
                && fromSnapshot.alertResult.isH1DirectionAlignmentPassed;

            // 実測価格を含む通常版のEMA200判定を通過した場合だけ記録する。
            Mtf3In3JudgeStep step = strategy.getJudgeStep();
            fromSnapshot.isEma200ConfirmationPassed = step == MTF3IN3_JUDGE_PASSED
                || step == MTF3IN3_JUDGE_HIGHER_CONFIRMATION;

            fromSnapshot.analysisSnapshotText = "|ENTRY_POLICY=ZIGZAG_ELLIOT_V1|H4_WAVE_FILTER=OFF";
            EaTextUtil::appendField(fromSnapshot.analysisSnapshotText, "CORRECTION_TIME_FRAME",
                EnumToString(strategy.getCorrectionTimeFrame()));
            this.appendAnalysisSnapshot(fromSnapshot.analysisSnapshotText, "SELECTED", selected);
            this.recordIndicatorResult(fromSnapshot, strategy, fromElliotAll, selected);

            return true;
        }

        evaluator.release();

        EaStrategyDecisionResult::apply(fromSnapshot, true);
        if (!fromSnapshot.isJudge) {
            fromSnapshot.reasonCode = this.getJudgeRejectReason(fromSnapshot);
        }

        return true;
    }

private:
    /** 統合EAの通常版判定を選択する場合true。 */
    bool useIndicator;

    /** D1・H4の片足補正を行う場合true。 */
    bool directionCorrectionEnabled;

    /**
     * 共通Judgeの評価順に沿って診断用のNG理由を選ぶ。
     */
    string getJudgeRejectReason(H1EaStrategySnapshot &fromSnapshot) {
        if (fromSnapshot.spreadPips > 5.0) {
            return "SPREAD_TOO_WIDE";
        }

        if (fromSnapshot.h1Direction != fromSnapshot.h1WaveDirection) {
            return "H1_WAVE_DIRECTION_MISMATCH";
        }

        if (!fromSnapshot.isH1DirectionAlignmentPassed) {
            return "DIRECTION_ALIGNMENT_REJECTED";
        }

        if ((fromSnapshot.isBuy && fromSnapshot.h1GmmaTrendCount < 2)
                || (!fromSnapshot.isBuy && fromSnapshot.h1GmmaTrendCount > -2)) {
            return "H1_GMMA_TREND_REJECTED";
        }

        if ((fromSnapshot.isBuy && fromSnapshot.h1GmmaCrossCount < 2)
                || (!fromSnapshot.isBuy && fromSnapshot.h1GmmaCrossCount > -2)) {
            return "H1_GMMA_CROSS_REJECTED";
        }

        if (!fromSnapshot.isEma200ConfirmationPassed) {
            return "EMA200_DIRECTION_REJECTED";
        }

        return "JUDGE_REJECTED";
    }
};

#endif
