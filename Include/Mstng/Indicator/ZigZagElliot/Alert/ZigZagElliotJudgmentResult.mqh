//+------------------------------------------------------------------+
//|                                   ZigZagElliotJudgmentResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_JUDGMENT_RESULT_MQH
#define MSTNG_ZZE_JUDGMENT_RESULT_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>

/**
 * 通常版とMonitorの1回の判定結果。採用分析は戦略が所有し、今回の実行中だけ参照する。
 * 次の分析まで保持する比較パネル・DBには値だけを転記する。
 */
struct ZigZagElliotJudgmentResult {
    /** 判定で採用した分析。未採用の場合はNULL。 */
    ElliotAll *selected;

    /** 補正した時間足。 */
    ENUM_TIMEFRAMES correctionTimeFrame;

    /** 補正分析の準備待ち。 */
    bool pending;

    /** 採用できなかった理由。 */
    string rejectReason;

    /** 同じ分析で決定したアラートとエントリーの結果。 */
    Mtf3In3AlertResult result;

    /** DB保存時の元のアラート文言。 */
    string alertText;

    /** DB保存時の採用分析の文言。 */
    string judgmentAlertText;

    /**
     * analyze直後に、補正比較・履歴保存・表示に共通の結果を一度だけ取得する。
     */
    void capture(ExpertAdvisorMTF_3in3 *fromStrategy) {
        this.pending = fromStrategy.isJudgmentPreparationPending();
        this.selected = fromStrategy.getJudgmentElliotAll();
        this.correctionTimeFrame = fromStrategy.getCorrectionTimeFrame();
        this.rejectReason = fromStrategy.getJudgmentAnalysisRejectReason();
        this.result = fromStrategy.getAlertResult();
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
