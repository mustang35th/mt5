//+------------------------------------------------------------------+
//|                ZigZagElliotH1StudyConditionStabilityExporter.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.02"
#property script_show_inputs

#include <Arrays\ArrayDouble.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyConditionAggregation.mqh>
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
                bool isConsistent = isConditionGroupConsistent(
                    allRow,
                    buyRow,
                    sellRow,
                    candidateCount
                )
                    && allRow.eligibleOutcomeCount
                        == buyRow.eligibleOutcomeCount
                            + sellRow.eligibleOutcomeCount
                    && allRow.missingOutcomeCount
                        == buyRow.missingOutcomeCount
                            + sellRow.missingOutcomeCount
                    && allRow.futureH1GapCount
                        == buyRow.futureH1GapCount
                            + sellRow.futureH1GapCount
                    && allRow.otherFailureCount
                        == buyRow.otherFailureCount
                            + sellRow.otherFailureCount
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
                true,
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
