//+------------------------------------------------------------------+
//|                                   ZigZagElliotJudgmentResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_JUDGMENT_RESULT_MQH
#define MSTNG_ZZE_JUDGMENT_RESULT_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3AddedPointPolicy.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>

/**
 * 通常版とMonitorの1回の判定結果。採用分析は戦略が所有し、今回の実行中だけ参照する。
 * 次の分析まで保持する比較パネル・DBには値だけを転記する。
 */
struct ZigZagElliotJudgmentResult {
    /** 補正前のシグナル基準ポイントのサーバー時刻。 */
    datetime signalTime;

    /** 補正前の売買方向。 */
    bool signalIsBuy;

    /** 判定で採用した分析。未採用の場合はNULL。 */
    ElliotAll *selected;

    /** 補正した時間足。 */
    ENUM_TIMEFRAMES correctionTimeFrame;

    /** 採用した2足目の補正時間足。 */
    ENUM_TIMEFRAMES secondCorrectionTimeFrame;

    /** ENTRY判定が参照したH1親波。 */
    H1RangeWarning entryRange;

    /** 未消費の準備方向。表示が不要な場合は0。 */
    int preparationDirection;

    /** 補正分析の準備待ち。 */
    bool pending;

    /** 戦略が最後に評価した条件。 */
    Mtf3In3JudgeStep step;

    /** 採用できなかった理由。 */
    string rejectReason;

    /** 上位足の追加点判定で停止した場合だけ、現在足の追加点と区別する。 */
    string higherPointReason;

    /** 同じ分析で決定したアラートとエントリーの結果。 */
    Mtf3In3AlertResult result;

    /** DB保存時の元のアラート文言。 */
    string alertText;

    /** DB保存時の採用分析の文言。 */
    string judgmentAlertText;

    /**
     * 回数復元・仮判定の前に元分析の基準を固定する。ポイントがなければ判定を延期する。
     */
    bool captureSource(ElliotAll *fromOriginal) {
        if (fromOriginal == NULL || fromOriginal.elliotCurrent == NULL) {
            return false;
        }

        ZigZagPoint *point = fromOriginal.elliotCurrent.getLatestPoint2();
        if (point == NULL) {
            return false;
        }

        this.signalTime = point.barTime;
        this.signalIsBuy = fromOriginal.elliotCurrent.isBuy;

        return true;
    }

    /**
     * 共通条件で一度だけ判定し、戦略の次回実行前に結果を取得する。
     * 回数管理は通常版の確定用、Monitorの仮判定用を呼出側で選ぶ。
     */
    void analyzeAndCapture(ExpertAdvisorMTF_3in3 *fromStrategy, ElliotAll *fromOriginal, SignalCount *fromCount) {
        fromStrategy.analyze(fromOriginal, fromCount, ZZE_ENTRY_SIGNAL_COUNT, EA_CSV_DISABLED);
        this.capture(fromStrategy);
    }

    /**
     * analyze直後に、補正比較・履歴保存・表示に共通の結果を一度だけ取得する。
     */
    void capture(ExpertAdvisorMTF_3in3 *fromStrategy) {
        this.step = fromStrategy.getJudgeStep();
        this.pending = fromStrategy.isJudgmentPreparationPending();
        this.selected = fromStrategy.getJudgmentElliotAll();
        this.correctionTimeFrame = fromStrategy.getCorrectionTimeFrame();
        this.rejectReason = fromStrategy.getJudgmentAnalysisRejectReason();
        this.result = fromStrategy.getAlertResult();
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        if (this.selected != NULL) {
            this.secondCorrectionTimeFrame = this.selected.secondCorrectionTimeFrame;
        }

        this.higherPointReason = "";
        if (this.step == MTF3IN3_JUDGE_ZIGZAG && this.selected != NULL && this.selected.elliotCurrent != NULL) {
            ZigZagPoint *current = this.selected.elliotCurrent.getLatestPoint();
            if (current != NULL && !current.isAddedPoint) {
                int count = Mtf3In3AddedPointPolicy::countHigher(this.selected);
                if (count < 0) {
                    this.higherPointReason = "上位足のZigZag未取得";
                } else {
                    this.higherPointReason = "上位追加点" + IntegerToString(count) + "足で上限超過";
                }
            }
        }

        this.preparationDirection = 0;
        this.entryRange = fromStrategy.getEntryH1Range();
    }

    /**
     * 通常版は分析時の回数、Monitorは通貨ごとの確定回数を使う。
     */
    void capturePreparation(ExpertAdvisorMTF_3in3 *fromStrategy, SignalCount *fromSignalCount = NULL) {
        this.preparationDirection = fromStrategy.getBackgroundPreparationDirection(fromSignalCount);
    }

    /**
     * アラートDBへの保存対象だけ文言を生成する。
     */
    void captureAlertText(ExpertAdvisorMTF_3in3 *fromStrategy) {
        this.alertText = fromStrategy.alertText;
        this.judgmentAlertText = fromStrategy.getJudgmentAlertText();
    }
};

#endif // MSTNG_ZZE_JUDGMENT_RESULT_MQH
