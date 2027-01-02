//+------------------------------------------------------------------+
//|                      ZigZagElliotH1StudyConditionAggregation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_CONDITION_AGGREGATION_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_CONDITION_AGGREGATION_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyConditionRules.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionSource.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionStats.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 条件安定性の集計分類。
 */
struct ZigZagElliotH1StudyConditionStabilityDimension {
    /** 分類種別。 */
    string dimensionType;

    /** 分類値。 */
    string dimensionValue;

    /**
     * 全フィールドを初期化する。
     */
    void reset() {
        this.dimensionType = "";
        this.dimensionValue = "";
    }
};

/**
 * 分類バケットを含む集計行位置を取得する。
 *
 * @param fromDimensionIndex 分類バケット位置。
 * @param fromRuleIndex 条件配置位置。
 * @param fromConfirmationIndex 確認本数配置位置。
 * @param fromHorizonIndex 評価期間配置位置。
 * @param fromSideScopeIndex 方向集計配置位置。
 * @return 集計行配置位置。
 */
int getConditionRowIndex(
    const int fromDimensionIndex,
    const int fromRuleIndex,
    const int fromConfirmationIndex,
    const int fromHorizonIndex,
    const int fromSideScopeIndex
) {
    return fromDimensionIndex * conditionRowsPerDimension
        + getConditionRowIndex(
            fromRuleIndex,
            fromConfirmationIndex,
            fromHorizonIndex,
            fromSideScopeIndex
        );
}

/**
 * 条件別・安定性集計の全行を確保し、途中失敗時も中央値領域を解放できるようにする。
 */
bool allocateConditionRows(const int fromDimensionCount,
        ZigZagElliotH1StudyConditionBreakdownRow &fromRows[], Logger &fromLogger,
        const string fromMethodName) {
    int count = fromDimensionCount * conditionRowsPerDimension;
    if (fromDimensionCount <= 0 || ArrayResize(fromRows, count) != count
            || ArrayResize(conditionMedianSamples, count) != count) {
        fromLogger.error(fromMethodName, "Aggregation array allocation failed.");

        return false;
    }

    for (int i = 0; i < count; i++) {
        conditionMedianSamples[i] = NULL;
    }

    return true;
}

/**
 * 1分類分の条件・確認本数・評価期間・売買方向を同じ順序で初期化する。
 * @param fromSampleStep 集計種別に応じた中央値サンプルの確保単位。
 */
bool initializeConditionDimension(const int fromDimensionIndex,
        const string fromDimensionType, const string fromDimensionValue,
        const int fromSampleStep, ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
        Logger &fromLogger, const string fromMethodName) {
    for (int i = 0; i < conditionRuleCount; i++) {
        for (int j = 0; j < conditionConfirmationCount; j++) {
            for (int k = 0; k < studyHorizonCount; k++) {
                for (int sideIndex = 0; sideIndex < studySideScopeCount; sideIndex++) {
                    int rowIndex = getConditionRowIndex(fromDimensionIndex, i, j, k, sideIndex);
                    fromRows[rowIndex].reset();
                    fromRows[rowIndex].dimensionType = fromDimensionType;
                    fromRows[rowIndex].dimensionValue = fromDimensionValue;
                    fromRows[rowIndex].conditionOrder = i + 1;
                    fromRows[rowIndex].conditionRule = getConditionRuleName(i);
                    fromRows[rowIndex].conditionExpression = getConditionExpression(i);
                    fromRows[rowIndex].sideScope = getStudySideScope(sideIndex);
                    fromRows[rowIndex].confirmationH1Count = j + 1;
                    fromRows[rowIndex].horizonH1Bars = getStudyHorizonH1Bars(k);

                    conditionMedianSamples[rowIndex] = new CArrayDouble;
                    if (CheckPointer(conditionMedianSamples[rowIndex]) != POINTER_DYNAMIC
                            || !conditionMedianSamples[rowIndex].Step(fromSampleStep)) {
                        fromLogger.error(fromMethodName, StringFormat(
                            "Median sample allocation failed. row=%d", rowIndex));

                        return false;
                    }
                }
            }
        }
    }

    return true;
}

/**
 * 分類種別と分類値に一致する配置位置を取得する。
 *
 * @param fromDimensions 分類一覧。
 * @param fromDimensionType 分類種別。
 * @param fromDimensionValue 分類値。
 * @return 一致位置。存在しない場合は-1。
 */
int findConditionDimensionIndex(
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    const string fromDimensionType,
    const string fromDimensionValue
) {
    int dimensionCount = ArraySize(fromDimensions);

    for (int i = 0; i < dimensionCount; i++) {
        if (fromDimensions[i].dimensionType == fromDimensionType
                && fromDimensions[i].dimensionValue
                    == fromDimensionValue) {
            return i;
        }
    }

    return -1;
}

/**
 * Episode開始JSTに対応するYEAR分類位置を取得する。
 *
 * @param fromEpisodeStartJstTime Episode開始JST。
 * @param fromDimensions 分類一覧。
 * @return YEAR分類位置。取得できない場合は-1。
 */
int findConditionYearDimensionIndex(
    const datetime fromEpisodeStartJstTime,
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[]
) {
    MqlDateTime dateParts;

    if (!TimeToStruct(fromEpisodeStartJstTime, dateParts)) {
        return -1;
    }

    return findConditionDimensionIndex(
        fromDimensions,
        "YEAR",
        IntegerToString(dateParts.year)
    );
}

/**
 * Episode開始JSTに対応するQUARTER分類位置を取得する。
 *
 * @param fromEpisodeStartJstTime Episode開始JST。
 * @param fromDimensions 分類一覧。
 * @return QUARTER分類位置。取得できない場合は-1。
 */
int findConditionQuarterDimensionIndex(
    const datetime fromEpisodeStartJstTime,
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[]
) {
    MqlDateTime dateParts;

    if (!TimeToStruct(fromEpisodeStartJstTime, dateParts)) {
        return -1;
    }

    int quarter = (dateParts.mon - 1) / 3 + 1;

    return findConditionDimensionIndex(
        fromDimensions,
        "QUARTER",
        StringFormat("%d-Q%d", dateParts.year, quarter)
    );
}

/**
 * 1候補を4期間およびALL・売買方向へ集計する。
 *
 * @param fromRows 同一Streamの時系列昇順行。
 * @param fromRuleIndex 条件配列位置。
 * @param fromConfirmationIndex 確認本数配列位置。
 * @param fromEpisodeStartIndex Episode開始位置。
 * @param fromConfirmationRowIndex 確認Observation位置。
 * @param fromSide BUYまたはSELL。
 * @param fromDimensionIndices 加算する分類の位置一覧。
 * @param fromSummaryRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 集計できた場合true。
 */
bool aggregateConditionCandidate(
    const ZigZagElliotH1StudyObservationRow &fromRows[],
    const int fromRuleIndex,
    const int fromConfirmationIndex,
    const int fromEpisodeStartIndex,
    const int fromConfirmationRowIndex,
    const string fromSide,
    const int &fromDimensionIndices[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromSummaryRows[],
    Logger &fromLogger
) {
    int entryIndex = -1;
    bool isEligible = findConditionEligibleEntryIndex(
        fromRows,
        fromEpisodeStartIndex,
        fromConfirmationRowIndex,
        entryIndex
    );
    double entrySpreadPips = 0.0;

    if (isEligible) {
        entrySpreadPips = fromRows[entryIndex].spreadPips;
    }

    int sideScopeIndex = 2;

    if (fromSide == "BUY") {
        sideScopeIndex = 1;
    }

    int dimensionCount = ArraySize(fromDimensionIndices);

    for (int i = 0; i < studyHorizonCount; i++) {
        ZigZagElliotH1StudyOutcomeCalculationResult result;
        result.reset();

        if (isEligible) {
            ZigZagElliotH1StudyOutcomeCalculator::calculate(
                fromRows,
                entryIndex,
                fromSide,
                getStudyHorizonH1Bars(i),
                result
            );
        }

        for (int j = 0; j < dimensionCount; j++) {
            int allRowIndex = getConditionRowIndex(
                fromDimensionIndices[j],
                fromRuleIndex,
                fromConfirmationIndex,
                i,
                0
            );
            int sideRowIndex = getConditionRowIndex(
                fromDimensionIndices[j],
                fromRuleIndex,
                fromConfirmationIndex,
                i,
                sideScopeIndex
            );

            if (!addConditionOutcome(
                    allRowIndex,
                    isEligible,
                    entrySpreadPips,
                    result,
                    fromSummaryRows,
                    fromLogger
                ) || !addConditionOutcome(
                    sideRowIndex,
                    isEligible,
                    entrySpreadPips,
                    result,
                    fromSummaryRows,
                    fromLogger
                )) {
                return false;
            }
        }
    }

    return true;
}

/**
 * 1Streamを6条件のルール固有Episodeへ分解して集計する。
 *
 * @param fromStream 取得対象Stream。
 * @param fromQueryService 参照元DB Query Service。
 * @param fromDimensions 安定性集計の分類一覧。内訳集計では空配列。
 * @param fromStability 年・四半期・銘柄の分類も集計する場合true。
 * @param fromSummaryRows 集計行配列。
 * @param fromCandidateCount 処理済み候補Entry数。
 * @param fromLogger ロガー。
 * @return Streamを集計できた場合true。
 */
bool processConditionStream(
    ZigZagElliotH1StudyStreamKey &fromStream,
    ZigZagElliotH1StudyQueryService &fromQueryService,
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    const bool fromStability,
    ZigZagElliotH1StudyConditionBreakdownRow &fromSummaryRows[],
    long &fromCandidateCount,
    Logger &fromLogger
) {
    int dimensionIndices[];
    int dimensionCount = 1;

    if (fromStability) {
        dimensionCount = 4;
    }

    if (ArrayResize(dimensionIndices, dimensionCount) != dimensionCount) {
        fromLogger.error(__FUNCTION__, "Dimension array allocation failed.");

        return false;
    }

    dimensionIndices[0] = 0;

    if (fromStability) {
        dimensionIndices[0] = findConditionDimensionIndex(
            fromDimensions,
            "OVERALL",
            "ALL"
        );
        dimensionIndices[3] = findConditionDimensionIndex(
            fromDimensions,
            "SYMBOL",
            fromStream.symbolName
        );

        if (dimensionIndices[0] < 0 || dimensionIndices[3] < 0) {
            fromLogger.error(
                __FUNCTION__,
                "Stream dimension was not found. symbol=" + fromStream.symbolName
            );

            return false;
        }
    }

    ZigZagElliotH1StudyObservationRow rows[];

    if (!fromQueryService.findObservations(fromStream, rows)) {
        fromLogger.error(
            __FUNCTION__,
            "Observation read failed. symbol=" + fromStream.symbolName
        );

        return false;
    }

    int rowCount = ArraySize(rows);

    for (int i = 0; i < conditionRuleCount; i++) {
        int rowIndex = 0;

        while (rowIndex < rowCount) {
            if (IsStopped()) {
                fromLogger.error(__FUNCTION__, "Condition export was stopped.");

                return false;
            }

            int episodeStartIndex = rowIndex;
            string side = "";
            int episodeEndIndex = findStudyEpisodeEnd(rows, episodeStartIndex, i, side);
            if (side == "") {
                rowIndex++;
                continue;
            }

            datetime episodeStartJstTime =
                rows[episodeStartIndex].anchorJstTime;

            if (episodeStartJstTime >= studyFromJstTime
                    && episodeStartJstTime < studyToJstTime) {
                if (fromStability) {
                    dimensionIndices[1] = findConditionYearDimensionIndex(
                        episodeStartJstTime,
                        fromDimensions
                    );
                    dimensionIndices[2] =
                        findConditionQuarterDimensionIndex(
                            episodeStartJstTime,
                            fromDimensions
                        );

                    if (dimensionIndices[1] < 0 || dimensionIndices[2] < 0) {
                        fromLogger.error(
                            __FUNCTION__,
                            StringFormat(
                                "Period dimension was not found. time=%s",
                                TimeToString(
                                    episodeStartJstTime,
                                    TIME_DATE | TIME_SECONDS
                                )
                            )
                        );

                        return false;
                    }
                }

                int confirmationLimit = episodeEndIndex
                    - episodeStartIndex + 1;

                if (confirmationLimit > conditionConfirmationCount) {
                    confirmationLimit = conditionConfirmationCount;
                }

                for (int j = 0; j < confirmationLimit; j++) {
                    int confirmationRowIndex = episodeStartIndex + j;

                    if (!aggregateConditionCandidate(
                            rows,
                            i,
                            j,
                            episodeStartIndex,
                            confirmationRowIndex,
                            side,
                            dimensionIndices,
                            fromSummaryRows,
                            fromLogger
                        )) {
                        return false;
                    }

                    fromCandidateCount++;

                    if (fromCandidateCount % (long)progressInterval == 0) {
                        fromLogger.info(
                            __FUNCTION__,
                            StringFormat(
                                "Condition aggregation progress. candidates=%I64d symbol=%s rule=%s",
                                fromCandidateCount,
                                fromStream.symbolName,
                                getConditionRuleName(i)
                            )
                        );
                    }
                }
            }

            rowIndex = episodeEndIndex + 1;
        }
    }

    return true;
}

/**
 * 参照R1だけで条件と確認本数ごとの候補数を照合する。
 */
bool validateConditionCandidateCount(const bool fromReference, const int fromRuleIndex,
        const int fromConfirmationIndex, const long fromCandidateCount,
        Logger &fromLogger, const string fromMethodName) {
    if (!fromReference) {
        return true;
    }

    long expectedCount = getConditionReferenceCandidateCount(fromRuleIndex, fromConfirmationIndex);
    if (fromCandidateCount == expectedCount) {
        return true;
    }

    fromLogger.error(fromMethodName, StringFormat(
        "Reference candidate count mismatch. rule=%s confirmation=%d expected=%I64d actual=%I64d",
        getConditionRuleName(fromRuleIndex), fromConfirmationIndex + 1, expectedCount, fromCandidateCount));

    return false;
}

/**
 * 最初の集計期間から求めた候補数を実際の処理件数と照合する。
 */
bool validateConditionProcessedCount(const long fromProcessedCount, const long fromGroupedCount,
        Logger &fromLogger, const string fromMethodName) {
    if (fromProcessedCount == fromGroupedCount) {
        return true;
    }

    fromLogger.error(fromMethodName, StringFormat("Processed candidate count mismatch. processed=%I64d grouped=%I64d",
        fromProcessedCount, fromGroupedCount));

    return false;
}

/**
 * 参照R1の候補総数と全期間のOutcome総数を照合する。
 */
bool matchesConditionReferenceTotals(const long fromCandidateCount) {
    return fromCandidateCount == conditionReferenceCandidateCount
        && fromCandidateCount * studyHorizonCount == conditionReferenceOutcomeCount;
}

/**
 * 各期間の候補数、結果内訳と売買方向別の合計を照合する。
 */
bool isConditionGroupConsistent(
    const ZigZagElliotH1StudyConditionBreakdownRow &fromAllRow,
    const ZigZagElliotH1StudyConditionBreakdownRow &fromBuyRow,
    const ZigZagElliotH1StudyConditionBreakdownRow &fromSellRow,
    const long fromCandidateCount
) {
    return fromAllRow.candidateEntryCount
        == fromCandidateCount
        && fromAllRow.candidateEntryCount
            == fromAllRow.ineligibleEntryCount
                + fromAllRow.eligibleEntryCount
        && fromAllRow.eligibleOutcomeCount
            == fromAllRow.calculatedOutcomeCount
                + fromAllRow.failedOutcomeCount
        && fromAllRow.missingOutcomeCount == 0
        && fromAllRow.failedOutcomeCount
            == fromAllRow.futureH1GapCount
                + fromAllRow.otherFailureCount
        && fromAllRow.calculatedOutcomeCount
            == fromAllRow.winningCount
                + fromAllRow.losingCount
                + fromAllRow.breakevenCount
        && fromAllRow.candidateEntryCount
            == fromBuyRow.candidateEntryCount
                + fromSellRow.candidateEntryCount
        && fromAllRow.ineligibleEntryCount
            == fromBuyRow.ineligibleEntryCount
                + fromSellRow.ineligibleEntryCount
        && fromAllRow.eligibleEntryCount
            == fromBuyRow.eligibleEntryCount
                + fromSellRow.eligibleEntryCount
        && fromAllRow.calculatedOutcomeCount
            == fromBuyRow.calculatedOutcomeCount
                + fromSellRow.calculatedOutcomeCount
        && fromAllRow.failedOutcomeCount
            == fromBuyRow.failedOutcomeCount
                + fromSellRow.failedOutcomeCount
        && fromAllRow.winningCount
            == fromBuyRow.winningCount + fromSellRow.winningCount
        && fromAllRow.losingCount
            == fromBuyRow.losingCount + fromSellRow.losingCount
        && fromAllRow.breakevenCount
            == fromBuyRow.breakevenCount
                + fromSellRow.breakevenCount;
}

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_CONDITION_AGGREGATION_MQH
