//+------------------------------------------------------------------+
//|                ZigZagElliotH1StudyConditionBreakdownExporter.mq5 |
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

/**
 * 全集計行と中央値サンプル領域を初期化する。
 *
 * @param fromRows 集計行配列。
 * @param fromLogger ロガー。
 * @return 初期化できた場合true。
 */
bool initializeConditionRows(
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    Logger &fromLogger
) {
    if (ArrayResize(fromRows, conditionRowsPerDimension)
            != conditionRowsPerDimension
            || ArrayResize(
                conditionMedianSamples,
                conditionRowsPerDimension
            ) != conditionRowsPerDimension) {
        fromLogger.error(__FUNCTION__, "Aggregation array allocation failed.");

        return false;
    }

    for (int i = 0; i < conditionRowsPerDimension; i++) {
        conditionMedianSamples[i] = NULL;
    }

    for (int i = 0; i < conditionRuleCount; i++) {
        for (int j = 0; j < conditionConfirmationCount; j++) {
            for (int k = 0; k < studyHorizonCount; k++) {
                for (int sideIndex = 0;
                        sideIndex < studySideScopeCount;
                        sideIndex++) {
                    int rowIndex = getConditionRowIndex(
                        i,
                        j,
                        k,
                        sideIndex
                    );
                    fromRows[rowIndex].reset();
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
                            || !conditionMedianSamples[rowIndex].Step(1024)) {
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

    return true;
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

        int allRowIndex = getConditionRowIndex(
            fromRuleIndex,
            fromConfirmationIndex,
            i,
            0
        );
        int sideRowIndex = getConditionRowIndex(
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

    return true;
}

/**
 * 1Streamを6条件のルール固有Episodeへ分解して集計する。
 *
 * @param fromStream 取得対象Stream。
 * @param fromQueryService 参照元DB Query Service。
 * @param fromSummaryRows 集計行配列。
 * @param fromCandidateCount 処理済み候補Entry数。
 * @param fromLogger ロガー。
 * @return Streamを集計できた場合true。
 */
bool processConditionStream(
    ZigZagElliotH1StudyStreamKey &fromStream,
    ZigZagElliotH1StudyQueryService &fromQueryService,
    ZigZagElliotH1StudyConditionBreakdownRow &fromSummaryRows[],
    long &fromCandidateCount,
    Logger &fromLogger
) {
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
 * 集計件数と方向分解の整合性を検証する。
 *
 * @param fromRows 集計行配列。
 * @param fromRunId Source Run ID。
 * @param fromProcessedCandidateCount 処理した候補Entry総数。
 * @param fromLogger ロガー。
 * @return 全検証に成功した場合true。
 */
bool validateConditionRows(
    ZigZagElliotH1StudyConditionBreakdownRow &fromRows[],
    const long fromRunId,
    const long fromProcessedCandidateCount,
    Logger &fromLogger
) {
    if (ArraySize(fromRows) != conditionRowsPerDimension) {
        fromLogger.error(__FUNCTION__, "Condition row count mismatch.");

        return false;
    }

    long firstHorizonCandidateCount = 0;

    for (int i = 0; i < conditionRuleCount; i++) {
        for (int j = 0; j < conditionConfirmationCount; j++) {
            int baselineIndex = getConditionRowIndex(i, j, 0, 0);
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

            for (int k = 0; k < studyHorizonCount; k++) {
                int allIndex = getConditionRowIndex(i, j, k, 0);
                int buyIndex = getConditionRowIndex(i, j, k, 1);
                int sellIndex = getConditionRowIndex(i, j, k, 2);
                ZigZagElliotH1StudyConditionBreakdownRow allRow =
                    fromRows[allIndex];
                ZigZagElliotH1StudyConditionBreakdownRow buyRow =
                    fromRows[buyIndex];
                ZigZagElliotH1StudyConditionBreakdownRow sellRow =
                    fromRows[sellIndex];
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
                    && allRow.calculatedOutcomeCount
                        == buyRow.calculatedOutcomeCount
                            + sellRow.calculatedOutcomeCount
                    && allRow.failedOutcomeCount
                        == buyRow.failedOutcomeCount
                            + sellRow.failedOutcomeCount
                    && allRow.winningCount
                        == buyRow.winningCount + sellRow.winningCount
                    && allRow.losingCount
                        == buyRow.losingCount + sellRow.losingCount
                    && allRow.breakevenCount
                        == buyRow.breakevenCount
                            + sellRow.breakevenCount;

                if (!isConsistent) {
                    fromLogger.error(
                        __FUNCTION__,
                        StringFormat(
                            "Condition group count mismatch. rule=%s confirmation=%d horizon=%d",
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
            && (firstHorizonCandidateCount
                    != conditionReferenceCandidateCount
                || firstHorizonCandidateCount * studyHorizonCount
                    != conditionReferenceOutcomeCount)) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "Reference total count mismatch. candidates=%I64d outcomes=%I64d",
                firstHorizonCandidateCount,
                firstHorizonCandidateCount * studyHorizonCount
            )
        );

        return false;
    }

    return true;
}

/**
 * 6累積条件・1/2/3本確認・4期間・ALL/BUY/SELLを集計する。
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
            || !validateConditionSourceRun("breakdown", runInfo, logger)) {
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

    ZigZagElliotH1StudyConditionBreakdownRow rows[];

    if (!initializeConditionRows(rows, logger)) {
        releaseConditionMedianSamples();
        rollbackConditionReadTransaction(databaseHandle, logger);

        return;
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Condition aggregation started. sourceRunId=%I64d streams=%d JST=[%s,%s) rules=%d",
            runInfo.runId,
            streamCount,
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

    ZigZagElliotH1StudyConditionCsv report(false);
    if (!report.writeConditionCsvAtomically(runInfo, rows, logger)) {
        logger.error(__FUNCTION__, "Condition breakdown CSV export failed.");

        return;
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Condition breakdown export finished. file=%s rows=%d candidates=%I64d outcomes=%I64d",
            report.getConditionOutputFileName(runInfo.runId),
            ArraySize(rows),
            candidateCount,
            candidateCount * studyHorizonCount
        )
    );
}
//+------------------------------------------------------------------+
