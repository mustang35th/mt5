//+------------------------------------------------------------------+
//|                                ZigZagElliotH1StudyStatistics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_MQH

/**
 * 基準成績と条件別集計に共通する33項目。
 */
struct ZigZagElliotH1StudyStatistics {
    /** ALL、BUYまたはSELL。 */
    string sideScope;

    /** 連続確認H1本数。 */
    int confirmationH1Count;

    /** 評価H1本数。 */
    int horizonH1Bars;

    /** 研究対象外を含む候補Entry数。 */
    long candidateEntryCount;

    /** 研究対象外Entry数。 */
    long ineligibleEntryCount;

    /** 研究対象Entry数。 */
    long eligibleEntryCount;

    /** 研究対象Entryに存在するOutcome数。 */
    long eligibleOutcomeCount;

    /** 計算成功Outcome数。 */
    long calculatedOutcomeCount;

    /** 計算不能Outcome数。 */
    long failedOutcomeCount;

    /** 存在しないOutcome数。 */
    long missingOutcomeCount;

    /** 将来H1 Gapによる計算不能数。 */
    long futureH1GapCount;

    /** 将来H1 Gap以外による計算不能数。 */
    long otherFailureCount;

    /** 研究対象に対する計算成功率。 */
    double calculationCoveragePercent;

    /** 研究対象に対する将来H1 Gap率。 */
    double dataGapRatePercent;

    /** Spread控除後損益が正の件数。 */
    long winningCount;

    /** Spread控除後損益が負の件数。 */
    long losingCount;

    /** Spread控除後損益が0の件数。 */
    long breakevenCount;

    /** 計算成功Outcomeに対する勝率。 */
    double winRatePercent;

    /** 成績統計を計算可能な場合true。 */
    bool isStatisticsAvailable;

    /** Spread控除後損益の合計。 */
    double netProfitSumPips;

    /** 方向別損益の平均。 */
    double averageGrossProfitPips;

    /** Spread控除後損益の平均。 */
    double averageNetProfitPips;

    /** Spread控除後損益の中央値。 */
    double medianNetProfitPips;

    /** 正のSpread控除後損益合計。 */
    double winningNetProfitSumPips;

    /** 負のSpread控除後損益の絶対値合計。 */
    double losingNetProfitAbsSumPips;

    /** Profit Factor。 */
    double profitFactor;

    /** AVAILABLE、INFINITE_NO_LOSS、NO_VARIATIONまたはNO_SAMPLE。 */
    string profitFactorStatus;

    /** MFE平均。 */
    double averageMfePips;

    /** MAE平均。 */
    double averageMaePips;

    /** 方向別損益のATR換算平均。 */
    double averageGrossProfitAtr;

    /** Spread控除後損益のATR換算平均。 */
    double averageNetProfitAtr;

    /** 最大利益へ最初に到達するまでのH1本数平均。 */
    double averageMaxProfitH1Bars;

    /** 研究対象Entryの取得時Spread平均。 */
    double averageEntrySpreadPips;

    /**
     * 全フィールドを初期化する。
     */
    void reset() {
        this.sideScope = "";
        this.confirmationH1Count = 0;
        this.horizonH1Bars = 0;
        this.candidateEntryCount = 0;
        this.ineligibleEntryCount = 0;
        this.eligibleEntryCount = 0;
        this.eligibleOutcomeCount = 0;
        this.calculatedOutcomeCount = 0;
        this.failedOutcomeCount = 0;
        this.missingOutcomeCount = 0;
        this.futureH1GapCount = 0;
        this.otherFailureCount = 0;
        this.calculationCoveragePercent = 0.0;
        this.dataGapRatePercent = 0.0;
        this.winningCount = 0;
        this.losingCount = 0;
        this.breakevenCount = 0;
        this.winRatePercent = 0.0;
        this.isStatisticsAvailable = false;
        this.netProfitSumPips = 0.0;
        this.averageGrossProfitPips = 0.0;
        this.averageNetProfitPips = 0.0;
        this.medianNetProfitPips = 0.0;
        this.winningNetProfitSumPips = 0.0;
        this.losingNetProfitAbsSumPips = 0.0;
        this.profitFactor = 0.0;
        this.profitFactorStatus = "NO_SAMPLE";
        this.averageMfePips = 0.0;
        this.averageMaePips = 0.0;
        this.averageGrossProfitAtr = 0.0;
        this.averageNetProfitAtr = 0.0;
        this.averageMaxProfitH1Bars = 0.0;
        this.averageEntrySpreadPips = 0.0;
    }

    /**
     * 対象Entry数を分母とする計算率と欠損率を求める。
     */
    void calculateCoverage() {
        if (this.eligibleEntryCount > 0) {
            this.calculationCoveragePercent = 100.0
                * (double)this.calculatedOutcomeCount
                / (double)this.eligibleEntryCount;
            this.dataGapRatePercent = 100.0
                * (double)this.futureH1GapCount
                / (double)this.eligibleEntryCount;
        }
    }

    /**
     * 各レポートが採用した標本数を分母として勝率と利益率を求める。
     * 確認本数比較では共通して計算できたEpisodeだけを対象とする。
     */
    template<typename Summary>
    static void calculateProfit(Summary &fromSummary, const long fromSampleCount) {
        fromSummary.isStatisticsAvailable = fromSampleCount > 0;

        if (fromSampleCount > 0) {
            fromSummary.winRatePercent = 100.0
                * (double)fromSummary.winningCount / (double)fromSampleCount;
        }

        if (fromSampleCount <= 0) {
            fromSummary.profitFactorStatus = "NO_SAMPLE";
        } else if (fromSummary.losingNetProfitAbsSumPips > 0.0) {
            fromSummary.profitFactorStatus = "AVAILABLE";
            fromSummary.profitFactor = fromSummary.winningNetProfitSumPips
                / fromSummary.losingNetProfitAbsSumPips;
        } else if (fromSummary.winningNetProfitSumPips > 0.0) {
            fromSummary.profitFactorStatus = "INFINITE_NO_LOSS";
        } else {
            fromSummary.profitFactorStatus = "NO_VARIATION";
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_MQH
