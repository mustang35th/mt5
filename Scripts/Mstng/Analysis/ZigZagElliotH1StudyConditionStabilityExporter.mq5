//+------------------------------------------------------------------+
//|                ZigZagElliotH1StudyConditionStabilityExporter.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.01"
#property script_show_inputs

#include <Arrays\ArrayDouble.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionCsv.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionRules.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionSource.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionStats.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyOutcomeCalculator.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyQueryService.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyReportAxis.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>

/** 既定R1の分類バケット数。 */
const int conditionReferenceDimensionCount = 39;

/** 既定R1の条件安定性集計CSV期待行数。 */
const int conditionReferenceRowCount = 8424;

/** 条件安定性の集計分類。 */
struct ZigZagElliotH1StudyConditionStabilityDimension {
    /** 分類種別。 */
    string dimensionType;

    /** 分類値。 */
    string dimensionValue;

    /** 全フィールドを初期化する。 */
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
 * 分類一覧へ一意な分類を追加する。
 *
 * @param fromDimensions 分類一覧。
 * @param fromDimensionType 分類種別。
 * @param fromDimensionValue 分類値。
 * @param fromLogger ロガー。
 * @return 追加できた場合true。
 */
bool addConditionDimension(
    ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    const string fromDimensionType,
    const string fromDimensionValue,
    Logger &fromLogger
) {
    if (fromDimensionType == "" || fromDimensionValue == "") {
        fromLogger.error(__FUNCTION__, "Dimension value is empty.");

        return false;
    }

    if (findConditionDimensionIndex(
            fromDimensions,
            fromDimensionType,
            fromDimensionValue
        ) >= 0) {
        fromLogger.error(
            __FUNCTION__,
            "Duplicate dimension. type=" + fromDimensionType
                + " value=" + fromDimensionValue
        );

        return false;
    }

    int dimensionIndex = ArraySize(fromDimensions);

    if (ArrayResize(fromDimensions, dimensionIndex + 1, 64)
            != dimensionIndex + 1) {
        fromLogger.error(__FUNCTION__, "Dimension array allocation failed.");

        return false;
    }

    fromDimensions[dimensionIndex].reset();
    fromDimensions[dimensionIndex].dimensionType = fromDimensionType;
    fromDimensions[dimensionIndex].dimensionValue = fromDimensionValue;

    return true;
}

/**
 * 研究期間とStreamから決定的な順序の分類一覧を構築する。
 *
 * @param fromStreams 参照元Stream一覧。
 * @param fromDimensions 分類一覧。
 * @param fromLogger ロガー。
 * @return 分類一覧を構築できた場合true。
 */
bool initializeConditionDimensions(
    const ZigZagElliotH1StudyStreamKey &fromStreams[],
    ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    Logger &fromLogger
) {
    ArrayResize(fromDimensions, 0);
    MqlDateTime fromDateParts;
    MqlDateTime toDateParts;

    if (!TimeToStruct(studyFromJstTime, fromDateParts)
            || !TimeToStruct(studyToJstTime - 1, toDateParts)) {
        fromLogger.error(__FUNCTION__, "Study range conversion failed.");

        return false;
    }

    if (!addConditionDimension(
            fromDimensions,
            "OVERALL",
            "ALL",
            fromLogger
        )) {
        return false;
    }

    for (int i = fromDateParts.year; i <= toDateParts.year; i++) {
        if (!addConditionDimension(
                fromDimensions,
                "YEAR",
                IntegerToString(i),
                fromLogger
            )) {
            return false;
        }
    }

    for (int i = fromDateParts.year; i <= toDateParts.year; i++) {
        for (int j = 1; j <= 4; j++) {
            if (!addConditionDimension(
                    fromDimensions,
                    "QUARTER",
                    StringFormat("%d-Q%d", i, j),
                    fromLogger
                )) {
                return false;
            }
        }
    }

    int streamCount = ArraySize(fromStreams);

    for (int i = 0; i < streamCount; i++) {
        if (findConditionDimensionIndex(
                fromDimensions,
                "SYMBOL",
                fromStreams[i].symbolName
            ) >= 0) {
            continue;
        }

        if (!addConditionDimension(
                fromDimensions,
                "SYMBOL",
                fromStreams[i].symbolName,
                fromLogger
            )) {
            return false;
        }
    }

    return true;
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
 * 全集計行と中央値サンプル領域を初期化する。
 *
 * @param fromDimensions 分類一覧。
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 初期化できた場合true。
 */
bool initializeConditionRows(
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    int dimensionCount = ArraySize(fromDimensions);
    int expectedRowCount = dimensionCount * conditionRowsPerDimension;

    if (dimensionCount <= 0
            || ArrayResize(fromRows, expectedRowCount) != expectedRowCount
            || ArrayResize(
                conditionMedianSamples,
                expectedRowCount
            ) != expectedRowCount) {
        fromLogger.error(__FUNCTION__, "Aggregation array allocation failed.");

        return false;
    }

    for (int i = 0; i < expectedRowCount; i++) {
        conditionMedianSamples[i] = NULL;
    }

    for (int dimensionIndex = 0;
            dimensionIndex < dimensionCount;
            dimensionIndex++) {
        for (int i = 0; i < conditionRuleCount; i++) {
            for (int j = 0; j < conditionConfirmationCount; j++) {
                for (int k = 0; k < studyHorizonCount; k++) {
                    for (int sideIndex = 0;
                            sideIndex < studySideScopeCount;
                            sideIndex++) {
                        int rowIndex = getConditionRowIndex(
                            dimensionIndex,
                            i,
                            j,
                            k,
                            sideIndex
                        );
                        fromRows[rowIndex].reset();
                        fromRows[rowIndex].dimensionType =
                            fromDimensions[dimensionIndex].dimensionType;
                        fromRows[rowIndex].dimensionValue =
                            fromDimensions[dimensionIndex].dimensionValue;
                        fromRows[rowIndex].conditionOrder = i + 1;
                        fromRows[rowIndex].conditionRule =
                            getConditionRuleName(i);
                        fromRows[rowIndex].conditionExpression =
                            getConditionExpression(i);
                        fromRows[rowIndex].sideScope =
                            getStudySideScope(sideIndex);
                        fromRows[rowIndex].confirmationH1Count = j + 1;
                        fromRows[rowIndex].horizonH1Bars =
                            getStudyHorizonH1Bars(k);
                        conditionMedianSamples[rowIndex] = new CArrayDouble;

                        if (CheckPointer(conditionMedianSamples[rowIndex])
                                != POINTER_DYNAMIC
                                || !conditionMedianSamples[rowIndex].Step(256)) {
                            fromLogger.error(
                                __FUNCTION__,
                                StringFormat(
                                    "Median sample allocation failed. row=%d",
                                    rowIndex
                                )
                            );

                            return false;
                        }
                    }
                }
            }
        }
    }

    return true;
}

/**
 * 1候補を4分類、4期間およびALL・売買方向へ集計する。
 *
 * @param fromRows 同一Streamの時系列昇順行。
 * @param fromRuleIndex 条件配列位置。
 * @param fromConfirmationIndex 確認本数配列位置。
 * @param fromEpisodeStartIndex Episode開始位置。
 * @param fromConfirmationRowIndex 確認Observation位置。
 * @param fromSide BUYまたはSELL。
 * @param fromOverallDimensionIndex OVERALL分類位置。
 * @param fromYearDimensionIndex YEAR分類位置。
 * @param fromQuarterDimensionIndex QUARTER分類位置。
 * @param fromSymbolDimensionIndex SYMBOL分類位置。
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
    const int fromOverallDimensionIndex,
    const int fromYearDimensionIndex,
    const int fromQuarterDimensionIndex,
    const int fromSymbolDimensionIndex,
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

        for (int dimensionSlot = 0; dimensionSlot < 4; dimensionSlot++) {
            int dimensionIndex = fromOverallDimensionIndex;

            if (dimensionSlot == 1) {
                dimensionIndex = fromYearDimensionIndex;
            } else if (dimensionSlot == 2) {
                dimensionIndex = fromQuarterDimensionIndex;
            } else if (dimensionSlot == 3) {
                dimensionIndex = fromSymbolDimensionIndex;
            }

            int allRowIndex = getConditionRowIndex(
                dimensionIndex,
                fromRuleIndex,
                fromConfirmationIndex,
                i,
                0
            );
            int sideRowIndex = getConditionRowIndex(
                dimensionIndex,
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
 * @param fromDimensions 分類一覧。
 * @param fromSummaryRows 集計行配列。
 * @param fromCandidateCount 処理済み候補Entry数。
 * @param fromLogger ロガー。
 * @return Streamを集計できた場合true。
 */
bool processConditionStream(
    ZigZagElliotH1StudyStreamKey &fromStream,
    ZigZagElliotH1StudyQueryService &fromQueryService,
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromSummaryRows[],
    long &fromCandidateCount,
    Logger &fromLogger
) {
    int overallDimensionIndex = findConditionDimensionIndex(
        fromDimensions,
        "OVERALL",
        "ALL"
    );
    int symbolDimensionIndex = findConditionDimensionIndex(
        fromDimensions,
        "SYMBOL",
        fromStream.symbolName
    );

    if (overallDimensionIndex < 0 || symbolDimensionIndex < 0) {
        fromLogger.error(
            __FUNCTION__,
            "Stream dimension was not found. symbol=" + fromStream.symbolName
        );

        return false;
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

            string side = classifyConditionSide(rows[rowIndex], i);

            if (side == "") {
                rowIndex++;
                continue;
            }

            int episodeStartIndex = rowIndex;
            int episodeEndIndex = rowIndex;

            while (episodeEndIndex + 1 < rowCount) {
                int nextIndex = episodeEndIndex + 1;
                string nextSide = classifyConditionSide(rows[nextIndex], i);

                if (nextSide != side
                        || !ZigZagElliotH1StudyOutcomeCalculator::
                            isConsecutiveMarketH1(
                                rows[episodeEndIndex].anchorBarTime,
                                rows[nextIndex].anchorBarTime
                            )) {
                    break;
                }

                episodeEndIndex = nextIndex;
            }

            datetime episodeStartJstTime =
                rows[episodeStartIndex].anchorJstTime;

            if (episodeStartJstTime >= studyFromJstTime
                    && episodeStartJstTime < studyToJstTime) {
                int yearDimensionIndex = findConditionYearDimensionIndex(
                    episodeStartJstTime,
                    fromDimensions
                );
                int quarterDimensionIndex =
                    findConditionQuarterDimensionIndex(
                        episodeStartJstTime,
                        fromDimensions
                    );

                if (yearDimensionIndex < 0 || quarterDimensionIndex < 0) {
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
                            overallDimensionIndex,
                            yearDimensionIndex,
                            quarterDimensionIndex,
                            symbolDimensionIndex,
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
 * 加算可能な集計値を合計する。
 *
 * @param fromTarget 合計先。
 * @param fromSource 加算元。
 */
void addConditionRawValues(
    ZigZagElliotH1StudyConditionBreakdownRow &fromTarget,
    ZigZagElliotH1StudyConditionBreakdownRow &fromSource
) {
    fromTarget.candidateEntryCount += fromSource.candidateEntryCount;
    fromTarget.ineligibleEntryCount += fromSource.ineligibleEntryCount;
    fromTarget.eligibleEntryCount += fromSource.eligibleEntryCount;
    fromTarget.eligibleOutcomeCount += fromSource.eligibleOutcomeCount;
    fromTarget.calculatedOutcomeCount += fromSource.calculatedOutcomeCount;
    fromTarget.failedOutcomeCount += fromSource.failedOutcomeCount;
    fromTarget.missingOutcomeCount += fromSource.missingOutcomeCount;
    fromTarget.futureH1GapCount += fromSource.futureH1GapCount;
    fromTarget.otherFailureCount += fromSource.otherFailureCount;
    fromTarget.winningCount += fromSource.winningCount;
    fromTarget.losingCount += fromSource.losingCount;
    fromTarget.breakevenCount += fromSource.breakevenCount;
    fromTarget.netProfitSumPips += fromSource.netProfitSumPips;
    fromTarget.grossProfitSumPips += fromSource.grossProfitSumPips;
    fromTarget.mfeSumPips += fromSource.mfeSumPips;
    fromTarget.maeSumPips += fromSource.maeSumPips;
    fromTarget.grossProfitSumAtr += fromSource.grossProfitSumAtr;
    fromTarget.netProfitSumAtr += fromSource.netProfitSumAtr;
    fromTarget.maxProfitH1BarsSum += fromSource.maxProfitH1BarsSum;
    fromTarget.entrySpreadSumPips += fromSource.entrySpreadSumPips;
    fromTarget.winningNetProfitSumPips +=
        fromSource.winningNetProfitSumPips;
    fromTarget.losingNetProfitAbsSumPips +=
        fromSource.losingNetProfitAbsSumPips;
}

/**
 * 浮動小数の生集計値が再加算誤差の範囲で一致するか判定する。
 *
 * @param fromExpected 期待値。
 * @param fromActual 実値。
 * @return 差の絶対値が1e-6以下の場合true。
 */
bool isConditionRawDoubleEqual(
    const double fromExpected,
    const double fromActual
) {
    return MathAbs(fromExpected - fromActual) <= 0.000001;
}

/**
 * 2行の加算可能な集計値が一致するか判定する。
 *
 * @param fromExpected 期待行。
 * @param fromActual 実行。
 * @return 全値が一致する場合true。
 */
bool isConditionRawValuesEqual(
    ZigZagElliotH1StudyConditionBreakdownRow &fromExpected,
    ZigZagElliotH1StudyConditionBreakdownRow &fromActual
) {
    return fromExpected.candidateEntryCount
            == fromActual.candidateEntryCount
        && fromExpected.ineligibleEntryCount
            == fromActual.ineligibleEntryCount
        && fromExpected.eligibleEntryCount == fromActual.eligibleEntryCount
        && fromExpected.eligibleOutcomeCount
            == fromActual.eligibleOutcomeCount
        && fromExpected.calculatedOutcomeCount
            == fromActual.calculatedOutcomeCount
        && fromExpected.failedOutcomeCount == fromActual.failedOutcomeCount
        && fromExpected.missingOutcomeCount
            == fromActual.missingOutcomeCount
        && fromExpected.futureH1GapCount == fromActual.futureH1GapCount
        && fromExpected.otherFailureCount == fromActual.otherFailureCount
        && fromExpected.winningCount == fromActual.winningCount
        && fromExpected.losingCount == fromActual.losingCount
        && fromExpected.breakevenCount == fromActual.breakevenCount
        && isConditionRawDoubleEqual(
            fromExpected.netProfitSumPips,
            fromActual.netProfitSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.grossProfitSumPips,
            fromActual.grossProfitSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.mfeSumPips,
            fromActual.mfeSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.maeSumPips,
            fromActual.maeSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.grossProfitSumAtr,
            fromActual.grossProfitSumAtr
        )
        && isConditionRawDoubleEqual(
            fromExpected.netProfitSumAtr,
            fromActual.netProfitSumAtr
        )
        && isConditionRawDoubleEqual(
            fromExpected.maxProfitH1BarsSum,
            fromActual.maxProfitH1BarsSum
        )
        && isConditionRawDoubleEqual(
            fromExpected.entrySpreadSumPips,
            fromActual.entrySpreadSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.winningNetProfitSumPips,
            fromActual.winningNetProfitSumPips
        )
        && isConditionRawDoubleEqual(
            fromExpected.losingNetProfitAbsSumPips,
            fromActual.losingNetProfitAbsSumPips
        );
}

/**
 * 1分類バケット内の件数と方向分解を検証する。
 *
 * @param fromDimensionIndex 分類バケット位置。
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 全集計行が整合する場合true。
 */
bool validateConditionDimensionRows(
    const int fromDimensionIndex,
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    for (int i = 0; i < conditionRuleCount; i++) {
        for (int j = 0; j < conditionConfirmationCount; j++) {
            int baselineIndex = getConditionRowIndex(
                fromDimensionIndex,
                i,
                j,
                0,
                0
            );
            long candidateCount = fromRows[baselineIndex].candidateEntryCount;

            for (int k = 0; k < studyHorizonCount; k++) {
                int allIndex = getConditionRowIndex(
                    fromDimensionIndex,
                    i,
                    j,
                    k,
                    0
                );
                int buyIndex = getConditionRowIndex(
                    fromDimensionIndex,
                    i,
                    j,
                    k,
                    1
                );
                int sellIndex = getConditionRowIndex(
                    fromDimensionIndex,
                    i,
                    j,
                    k,
                    2
                );
                ZigZagElliotH1StudyConditionBreakdownRow allRow =
                    fromRows[allIndex];
                ZigZagElliotH1StudyConditionBreakdownRow buyRow =
                    fromRows[buyIndex];
                ZigZagElliotH1StudyConditionBreakdownRow sellRow =
                    fromRows[sellIndex];
                ZigZagElliotH1StudyConditionBreakdownRow sideTotalRow;
                sideTotalRow.reset();
                addConditionRawValues(sideTotalRow, buyRow);
                addConditionRawValues(sideTotalRow, sellRow);
                bool isConsistent = allRow.candidateEntryCount
                        == candidateCount
                    && allRow.candidateEntryCount
                        == allRow.ineligibleEntryCount
                            + allRow.eligibleEntryCount
                    && allRow.eligibleOutcomeCount
                        == allRow.calculatedOutcomeCount
                            + allRow.failedOutcomeCount
                    && allRow.missingOutcomeCount == 0
                    && allRow.failedOutcomeCount
                        == allRow.futureH1GapCount
                            + allRow.otherFailureCount
                    && allRow.calculatedOutcomeCount
                        == allRow.winningCount
                            + allRow.losingCount
                            + allRow.breakevenCount
                    && allRow.candidateEntryCount
                        == buyRow.candidateEntryCount
                            + sellRow.candidateEntryCount
                    && allRow.ineligibleEntryCount
                        == buyRow.ineligibleEntryCount
                            + sellRow.ineligibleEntryCount
                    && allRow.eligibleEntryCount
                        == buyRow.eligibleEntryCount
                            + sellRow.eligibleEntryCount
                    && allRow.eligibleOutcomeCount
                        == buyRow.eligibleOutcomeCount
                            + sellRow.eligibleOutcomeCount
                    && allRow.calculatedOutcomeCount
                        == buyRow.calculatedOutcomeCount
                            + sellRow.calculatedOutcomeCount
                    && allRow.failedOutcomeCount
                        == buyRow.failedOutcomeCount
                            + sellRow.failedOutcomeCount
                    && allRow.missingOutcomeCount
                        == buyRow.missingOutcomeCount
                            + sellRow.missingOutcomeCount
                    && allRow.futureH1GapCount
                        == buyRow.futureH1GapCount
                            + sellRow.futureH1GapCount
                    && allRow.otherFailureCount
                        == buyRow.otherFailureCount
                            + sellRow.otherFailureCount
                    && allRow.winningCount
                        == buyRow.winningCount + sellRow.winningCount
                    && allRow.losingCount
                        == buyRow.losingCount + sellRow.losingCount
                    && allRow.breakevenCount
                        == buyRow.breakevenCount
                            + sellRow.breakevenCount
                    && isConditionRawValuesEqual(allRow, sideTotalRow);

                if (!isConsistent) {
                    fromLogger.error(
                        __FUNCTION__,
                        StringFormat(
                            "Condition group count mismatch. dimension=%s/%s rule=%s confirmation=%d horizon=%d",
                            allRow.dimensionType,
                            allRow.dimensionValue,
                            getConditionRuleName(i),
                            j + 1,
                            getStudyHorizonH1Bars(k)
                        )
                    );

                    return false;
                }
            }
        }
    }

    return true;
}

/**
 * 指定分類種別の再合算がOVERALLと一致するか検証する。
 *
 * @param fromDimensionType YEAR、QUARTERまたはSYMBOL。
 * @param fromOverallDimensionIndex OVERALL分類位置。
 * @param fromDimensions 分類一覧。
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 全集計行が一致する場合true。
 */
bool validateConditionDimensionTotals(
    const string fromDimensionType,
    const int fromOverallDimensionIndex,
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    int dimensionCount = ArraySize(fromDimensions);
    int matchedDimensionCount = 0;

    for (int rowOffset = 0;
            rowOffset < conditionRowsPerDimension;
            rowOffset++) {
        ZigZagElliotH1StudyConditionBreakdownRow totalRow;
        totalRow.reset();
        matchedDimensionCount = 0;

        for (int i = 0; i < dimensionCount; i++) {
            if (fromDimensions[i].dimensionType != fromDimensionType) {
                continue;
            }

            int rowIndex = i * conditionRowsPerDimension + rowOffset;
            addConditionRawValues(totalRow, fromRows[rowIndex]);
            matchedDimensionCount++;
        }

        int overallRowIndex = fromOverallDimensionIndex
            * conditionRowsPerDimension + rowOffset;

        if (matchedDimensionCount <= 0
                || !isConditionRawValuesEqual(
                    fromRows[overallRowIndex],
                    totalRow
                )) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "Dimension total mismatch. type=%s row=%d dimensions=%d",
                    fromDimensionType,
                    rowOffset,
                    matchedDimensionCount
                )
            );

            return false;
        }
    }

    return true;
}

/**
 * 各YEARに属する4つのQUARTER再合算がYEARと一致するか検証する。
 *
 * @param fromDimensions 分類一覧。
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 全YEARの全集計行が一致する場合true。
 */
bool validateConditionYearQuarterTotals(
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    int dimensionCount = ArraySize(fromDimensions);

    for (int yearDimensionIndex = 0;
            yearDimensionIndex < dimensionCount;
            yearDimensionIndex++) {
        if (fromDimensions[yearDimensionIndex].dimensionType != "YEAR") {
            continue;
        }

        string quarterPrefix =
            fromDimensions[yearDimensionIndex].dimensionValue + "-Q";

        for (int rowOffset = 0;
                rowOffset < conditionRowsPerDimension;
                rowOffset++) {
            ZigZagElliotH1StudyConditionBreakdownRow totalRow;
            totalRow.reset();
            int matchedQuarterCount = 0;

            for (int i = 0; i < dimensionCount; i++) {
                if (fromDimensions[i].dimensionType != "QUARTER"
                        || StringFind(
                            fromDimensions[i].dimensionValue,
                            quarterPrefix
                        ) != 0) {
                    continue;
                }

                int rowIndex = i * conditionRowsPerDimension + rowOffset;
                addConditionRawValues(totalRow, fromRows[rowIndex]);
                matchedQuarterCount++;
            }

            int yearRowIndex = yearDimensionIndex
                * conditionRowsPerDimension + rowOffset;

            if (matchedQuarterCount != 4
                    || !isConditionRawValuesEqual(
                        fromRows[yearRowIndex],
                        totalRow
                    )) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "YEAR and QUARTER total mismatch. year=%s row=%d quarters=%d",
                        fromDimensions[yearDimensionIndex].dimensionValue,
                        rowOffset,
                        matchedQuarterCount
                    )
                );

                return false;
            }
        }
    }

    return true;
}

/**
 * 集計件数、方向分解および分類再合算の整合性を検証する。
 *
 * @param fromDimensions 分類一覧。
 * @param fromRows 集計行配列。
 * @param fromRunId Source Run ID。
 * @param fromProcessedCandidateCount 処理した候補Entry総数。
 * @param fromLogger ロガー。
 * @return 全検証に成功した場合true。
 */
bool validateConditionRows(
    const ZigZagElliotH1StudyConditionStabilityDimension &fromDimensions[],
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    const long fromRunId,
    const long fromProcessedCandidateCount,
    Logger &fromLogger
) {
    int dimensionCount = ArraySize(fromDimensions);
    int expectedRowCount = dimensionCount * conditionRowsPerDimension;
    int overallDimensionIndex = findConditionDimensionIndex(
        fromDimensions,
        "OVERALL",
        "ALL"
    );

    if (dimensionCount <= 0
            || overallDimensionIndex < 0
            || ArraySize(fromRows) != expectedRowCount) {
        fromLogger.error(__FUNCTION__, "Condition row count mismatch.");

        return false;
    }

    for (int dimensionIndex = 0;
            dimensionIndex < dimensionCount;
            dimensionIndex++) {
        if (!validateConditionDimensionRows(
                dimensionIndex,
                fromRows,
                fromLogger
            )) {
            return false;
        }
    }

    long firstHorizonCandidateCount = 0;

    for (int i = 0; i < conditionRuleCount; i++) {
        for (int j = 0; j < conditionConfirmationCount; j++) {
            int baselineIndex = getConditionRowIndex(
                overallDimensionIndex,
                i,
                j,
                0,
                0
            );
            long candidateCount = fromRows[baselineIndex].candidateEntryCount;
            firstHorizonCandidateCount += candidateCount;

            if (isConditionReferenceConfiguration(fromRunId)) {
                long expectedCount = getConditionReferenceCandidateCount(i, j);

                if (candidateCount != expectedCount) {
                    fromLogger.error(
                        __FUNCTION__,
                        StringFormat(
                            "Reference candidate count mismatch. rule=%s confirmation=%d expected=%I64d actual=%I64d",
                            getConditionRuleName(i),
                            j + 1,
                            expectedCount,
                            candidateCount
                        )
                    );

                    return false;
                }
            }
        }
    }

    if (!validateConditionYearQuarterTotals(
            fromDimensions,
            fromRows,
            fromLogger
        ) || !validateConditionDimensionTotals(
            "YEAR",
            overallDimensionIndex,
            fromDimensions,
            fromRows,
            fromLogger
        ) || !validateConditionDimensionTotals(
            "QUARTER",
            overallDimensionIndex,
            fromDimensions,
            fromRows,
            fromLogger
        ) || !validateConditionDimensionTotals(
            "SYMBOL",
            overallDimensionIndex,
            fromDimensions,
            fromRows,
            fromLogger
        )) {
        return false;
    }

    if (fromProcessedCandidateCount != firstHorizonCandidateCount) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "Processed candidate count mismatch. processed=%I64d grouped=%I64d",
                fromProcessedCandidateCount,
                firstHorizonCandidateCount
            )
        );

        return false;
    }

    if (isConditionReferenceConfiguration(fromRunId)
            && (dimensionCount != conditionReferenceDimensionCount
                || expectedRowCount != conditionReferenceRowCount
                || firstHorizonCandidateCount
                    != conditionReferenceCandidateCount
                || firstHorizonCandidateCount * studyHorizonCount
                    != conditionReferenceOutcomeCount)) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "Reference total mismatch. dimensions=%d rows=%d candidates=%I64d outcomes=%I64d",
                dimensionCount,
                expectedRowCount,
                firstHorizonCandidateCount,
                firstHorizonCandidateCount * studyHorizonCount
            )
        );

        return false;
    }

    return true;
}

/**
 * 時期・通貨別に6累積条件・1/2/3本確認・4期間・方向を集計する。
 */
void OnStart() {
    Logger logger(LOG_INFO);

    if (!validateConditionInputs(logger)) {
        return;
    }

    SqliteDatabase sourceDatabase(
        sourceDatabaseFileName,
        databaseUseCommonFolder
    );

    if (!sourceDatabase.openReadOnly()) {
        logger.error(__FUNCTION__, "Source DB could not be opened read-only.");

        return;
    }

    ZigZagElliotH1StudyQueryService queryService(sourceDatabase.getHandle());
    int databaseHandle = sourceDatabase.getHandle();

    if (!DatabaseTransactionBegin(databaseHandle)) {
        logger.error(__FUNCTION__, "Read transaction could not be started.");

        return;
    }

    ZigZagElliotH1StudySourceRunInfo runInfo;

    if (!selectConditionSourceRun(queryService, runInfo, logger)
            || !validateConditionSourceRun("stability", runInfo, logger)) {
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    ZigZagElliotH1StudyStreamKey streams[];

    if (!queryService.findStreams(runInfo.runId, streams)) {
        logger.error(__FUNCTION__, "Observation Stream list read failed.");
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    int streamCount = ArraySize(streams);

    if (streamCount <= 0) {
        logger.error(__FUNCTION__, "Source Run has no Observation Stream.");
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    for (int i = 0; i < streamCount; i++) {
        if (streams[i].anchorTimeFrame != PERIOD_H1) {
            logger.error(
                __FUNCTION__,
                StringFormat(
                    "Non-H1 Stream is not supported. symbol=%s timeFrame=%d",
                    streams[i].symbolName,
                    streams[i].anchorTimeFrame
                )
            );
            rollbackConditionReadTransaction(databaseHandle, logger);

            return;
        }
    }

    ZigZagElliotH1StudyConditionStabilityDimension dimensions[];

    if (!initializeConditionDimensions(streams, dimensions, logger)) {
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    ZigZagElliotH1StudyConditionBreakdownRow rows[];

    if (!initializeConditionRows(dimensions, rows, logger)) {
        releaseConditionMedianSamples();
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Condition stability aggregation started. sourceRunId=%I64d streams=%d dimensions=%d JST=[%s,%s) rules=%d",
            runInfo.runId,
            streamCount,
            ArraySize(dimensions),
            TimeToString(studyFromJstTime, TIME_DATE | TIME_SECONDS),
            TimeToString(studyToJstTime, TIME_DATE | TIME_SECONDS),
            conditionRuleCount
        )
    );

    long candidateCount = 0;

    for (int i = 0; i < streamCount; i++) {
        if (!processConditionStream(
                streams[i],
                queryService,
                dimensions,
                rows,
                candidateCount,
                logger
            )) {
            releaseConditionMedianSamples();
            rollbackConditionReadTransaction(databaseHandle, logger);

            return;
        }
    }

    if (!finalizeConditionRows(rows, logger)
            || !validateConditionRows(
                dimensions,
                rows,
                runInfo.runId,
                candidateCount,
                logger
            )) {
        releaseConditionMedianSamples();
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    if (!DatabaseTransactionCommit(databaseHandle)) {
        logger.error(__FUNCTION__, "Read transaction commit failed.");
        rollbackConditionReadTransaction(databaseHandle, logger);
        releaseConditionMedianSamples();

        return;
    }

    releaseConditionMedianSamples();

    ZigZagElliotH1StudyConditionCsv report(true);
    if (!report.writeConditionCsvAtomically(runInfo, rows, logger)) {
        logger.error(__FUNCTION__, "Condition stability CSV export failed.");

        return;
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Condition stability export finished. file=%s rows=%d candidates=%I64d outcomes=%I64d",
            report.getConditionOutputFileName(runInfo.runId),
            ArraySize(rows),
            candidateCount,
            candidateCount * studyHorizonCount
        )
    );
}
//+------------------------------------------------------------------+
