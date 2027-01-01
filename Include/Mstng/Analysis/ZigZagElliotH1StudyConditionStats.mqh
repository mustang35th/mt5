//+------------------------------------------------------------------+
//|                            ZigZagElliotH1StudyConditionStats.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_STATS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_STATS_MQH

#include <Arrays\ArrayDouble.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionRules.mqh>
#include <Mstng\Log\Logger.mqh>

/** 中央値計算用サンプル配列。 */
CArrayDouble *conditionMedianSamples[];

/**
 * H1研究の1条件分の集計値。分類種別と分類値は安定性集計のみ使用する。
 */
struct ZigZagElliotH1StudyConditionBreakdownRow {
    /** 分類種別。 */
    string dimensionType;

    /** 分類値。 */
    string dimensionValue;

    /** 条件の表示順。 */
    int conditionOrder;

    /** 条件名。 */
    string conditionRule;

    /** 条件式。 */
    string conditionExpression;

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

    /** 研究対象Entryに対応するOutcome数。 */
    long eligibleOutcomeCount;

    /** 計算成功Outcome数。 */
    long calculatedOutcomeCount;

    /** 計算不能Outcome数。 */
    long failedOutcomeCount;

    /** 欠損Outcome数。 */
    long missingOutcomeCount;

    /** 将来H1 Gapによる計算不能数。 */
    long futureH1GapCount;

    /** 将来H1 Gap以外の計算不能数。 */
    long otherFailureCount;

    /** 研究対象に対する計算成功率。 */
    double calculationCoveragePercent;

    /** 研究対象に対する将来H1 Gap率。 */
    double dataGapRatePercent;

    /** Spread控除後損益が正の件数。 */
    long winningCount;

    /** Spread控除後損益が負の件数。 */
    long losingCount;

    /** Spread控除後損益が0相当の件数。 */
    long breakevenCount;

    /** 計算成功Outcomeに対する勝率。 */
    double winRatePercent;

    /** 成績統計が利用可能な場合true。 */
    bool isStatisticsAvailable;

    /** Spread控除後損益合計。 */
    double netProfitSumPips;

    /** Spread控除前損益合計。 */
    double grossProfitSumPips;

    /** MFE合計。 */
    double mfeSumPips;

    /** MAE合計。 */
    double maeSumPips;

    /** Spread控除前ATR換算損益合計。 */
    double grossProfitSumAtr;

    /** Spread控除後ATR換算損益合計。 */
    double netProfitSumAtr;

    /** 最大利益到達H1本数合計。 */
    double maxProfitH1BarsSum;

    /** 研究対象Entry Spread合計。 */
    double entrySpreadSumPips;

    /** Spread控除前損益平均。 */
    double averageGrossProfitPips;

    /** Spread控除後損益平均。 */
    double averageNetProfitPips;

    /** Spread控除後損益中央値。 */
    double medianNetProfitPips;

    /** 正のSpread控除後損益合計。 */
    double winningNetProfitSumPips;

    /** 負のSpread控除後損益絶対値合計。 */
    double losingNetProfitAbsSumPips;

    /** Profit Factor。 */
    double profitFactor;

    /** Profit Factorの状態。 */
    string profitFactorStatus;

    /** MFE平均。 */
    double averageMfePips;

    /** MAE平均。 */
    double averageMaePips;

    /** Spread控除前ATR換算損益平均。 */
    double averageGrossProfitAtr;

    /** Spread控除後ATR換算損益平均。 */
    double averageNetProfitAtr;

    /** 最大利益到達H1本数平均。 */
    double averageMaxProfitH1Bars;

    /** 研究対象Entry Spread平均。 */
    double averageEntrySpreadPips;

    /**
     * 全フィールドを初期化する。
     */
    void reset() {
        this.dimensionType = "";
        this.dimensionValue = "";
        this.conditionOrder = 0;
        this.conditionRule = "";
        this.conditionExpression = "";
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
        this.grossProfitSumPips = 0.0;
        this.mfeSumPips = 0.0;
        this.maeSumPips = 0.0;
        this.grossProfitSumAtr = 0.0;
        this.netProfitSumAtr = 0.0;
        this.maxProfitH1BarsSum = 0.0;
        this.entrySpreadSumPips = 0.0;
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
};

/**
 * 中央値サンプル領域を解放する。
 */
void releaseConditionMedianSamples() {
    int sampleCount = ArraySize(conditionMedianSamples);

    for (int i = 0; i < sampleCount; i++) {
        if (CheckPointer(conditionMedianSamples[i]) == POINTER_DYNAMIC) {
            delete conditionMedianSamples[i];
        }

        conditionMedianSamples[i] = NULL;
    }

    ArrayResize(conditionMedianSamples, 0);
}

/**
 * 1方向範囲の候補とOutcomeを集計する。
 *
 * @param fromRowIndex 集計行配列位置。
 * @param fromIsEligible 研究対象の場合true。
 * @param fromEntrySpreadPips Entry Spread。
 * @param fromResult Outcome計算結果。
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 集計できた場合true。
 */
bool addConditionOutcome(
    const int fromRowIndex,
    const bool fromIsEligible,
    const double fromEntrySpreadPips,
    ZigZagElliotH1StudyOutcomeCalculationResult &fromResult,
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    ZigZagElliotH1StudyConditionBreakdownRow row = fromRows[fromRowIndex];
    row.candidateEntryCount++;

    if (!fromIsEligible) {
        row.ineligibleEntryCount++;
        fromRows[fromRowIndex] = row;

        return true;
    }

    row.eligibleEntryCount++;
    row.eligibleOutcomeCount++;
    row.entrySpreadSumPips += fromEntrySpreadPips;

    if (fromResult.isCalculated != 1) {
        row.failedOutcomeCount++;

        if (fromResult.dataStatus == "FUTURE_H1_GAP") {
            row.futureH1GapCount++;
        } else {
            row.otherFailureCount++;
        }

        fromRows[fromRowIndex] = row;

        return true;
    }

    row.calculatedOutcomeCount++;
    row.netProfitSumPips += fromResult.spreadAdjustedProfitPips;
    row.grossProfitSumPips += fromResult.grossProfitPips;
    row.mfeSumPips += fromResult.mfePips;
    row.maeSumPips += fromResult.maePips;
    row.grossProfitSumAtr += fromResult.grossProfitAtr;
    row.netProfitSumAtr += fromResult.spreadAdjustedProfitAtr;
    row.maxProfitH1BarsSum += (double)fromResult.maxProfitH1Bars;

    if (fromResult.spreadAdjustedProfitPips
            > conditionProfitZeroEpsilonPips) {
        row.winningCount++;
        row.winningNetProfitSumPips +=
            fromResult.spreadAdjustedProfitPips;
    } else if (fromResult.spreadAdjustedProfitPips
            < -conditionProfitZeroEpsilonPips) {
        row.losingCount++;
        row.losingNetProfitAbsSumPips -=
            fromResult.spreadAdjustedProfitPips;
    } else {
        row.breakevenCount++;
    }

    if (CheckPointer(conditionMedianSamples[fromRowIndex])
            != POINTER_DYNAMIC
            || !conditionMedianSamples[fromRowIndex].Add(
                fromResult.spreadAdjustedProfitPips
            )) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "Median sample append failed. row=%d count=%I64d",
                fromRowIndex,
                row.calculatedOutcomeCount
            )
        );

        return false;
    }

    fromRows[fromRowIndex] = row;

    return true;
}

/**
 * 中央値と平均値を確定する。
 *
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 全集計値を確定できた場合true。
 */
bool finalizeConditionRows(
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    int rowCount = ArraySize(fromRows);

    for (int i = 0; i < rowCount; i++) {
        ZigZagElliotH1StudyConditionBreakdownRow row = fromRows[i];

        if (row.eligibleEntryCount > 0) {
            row.calculationCoveragePercent = 100.0
                * (double)row.calculatedOutcomeCount
                / (double)row.eligibleEntryCount;
            row.dataGapRatePercent = 100.0
                * (double)row.futureH1GapCount
                / (double)row.eligibleEntryCount;
            row.averageEntrySpreadPips = row.entrySpreadSumPips
                / (double)row.eligibleEntryCount;
        }

        row.isStatisticsAvailable = row.calculatedOutcomeCount > 0;

        if (row.isStatisticsAvailable) {
            double calculatedCount = (double)row.calculatedOutcomeCount;
            row.winRatePercent = 100.0
                * (double)row.winningCount / calculatedCount;
            row.averageGrossProfitPips = row.grossProfitSumPips
                / calculatedCount;
            row.averageNetProfitPips = row.netProfitSumPips
                / calculatedCount;
            row.averageMfePips = row.mfeSumPips / calculatedCount;
            row.averageMaePips = row.maeSumPips / calculatedCount;
            row.averageGrossProfitAtr = row.grossProfitSumAtr
                / calculatedCount;
            row.averageNetProfitAtr = row.netProfitSumAtr
                / calculatedCount;
            row.averageMaxProfitH1Bars = row.maxProfitH1BarsSum
                / calculatedCount;

            if (CheckPointer(conditionMedianSamples[i]) != POINTER_DYNAMIC
                    || conditionMedianSamples[i].Total()
                        != (int)row.calculatedOutcomeCount) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "Median sample count mismatch. row=%d expected=%I64d actual=%d",
                        i,
                        row.calculatedOutcomeCount,
                        conditionMedianSamples[i].Total()
                    )
                );

                return false;
            }

            conditionMedianSamples[i].Sort();
            int sampleCount = conditionMedianSamples[i].Total();
            int medianIndex = sampleCount / 2;

            if (sampleCount % 2 == 0) {
                row.medianNetProfitPips = 0.5
                    * (conditionMedianSamples[i].At(medianIndex - 1)
                        + conditionMedianSamples[i].At(medianIndex));
            } else {
                row.medianNetProfitPips =
                    conditionMedianSamples[i].At(medianIndex);
            }
        }

        if (row.calculatedOutcomeCount <= 0) {
            row.profitFactorStatus = "NO_SAMPLE";
        } else if (row.losingNetProfitAbsSumPips > 0.0) {
            row.profitFactorStatus = "AVAILABLE";
            row.profitFactor = row.winningNetProfitSumPips
                / row.losingNetProfitAbsSumPips;
        } else if (row.winningNetProfitSumPips > 0.0) {
            row.profitFactorStatus = "INFINITE_NO_LOSS";
        } else {
            row.profitFactorStatus = "NO_VARIATION";
        }

        fromRows[i] = row;
    }

    return true;
}

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_STATS_MQH
