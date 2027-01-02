//+------------------------------------------------------------------+
//|                         CurrencyStrengthCalculationSmokeTest.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.00"
#property script_show_inputs

#include <Mstng\Common\File\CommonFilePaths.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Database\Dao\Strength\CurrencyStrengthPairVoteDao.mqh>
#include <Mstng\Database\Dao\Strength\CurrencyStrengthResultDao.mqh>
#include <Mstng\Database\Dao\Strength\CurrencyStrengthRunDao.mqh>
#include <Mstng\Database\Service\CurrencyStrengthPersistenceService.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculator.mqh>
#include <Mstng\Strength\CurrencyStrengthClosedH1Vote.mqh>
#include <Mstng\Strength\CurrencyStrengthInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthPairVote.mqh>
#include <Mstng\Util\StringUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/** 全28通貨ペアが準備されるまでの待機上限秒。 */
input int timeoutSeconds = 600;

/** 集計の再試行間隔ミリ秒。 */
input int retryIntervalMilliseconds = 1000;

/** 1票ごとの詳細を出力する場合true。 */
input bool printVoteDetails = false;

/** 検証する票重み付け方式。 */
input CurrencyStrengthVoteWeightMode voteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

/** 実判定結果をデータベースへ保存する場合true。 */
input bool databaseEnabled = true;

/** 実判定結果の保存先データベースファイル名。 */
const string databaseFileName =
    MSTNG_SMOKE_FOLDER "mstng-currency-strength-calculation-smoke-test.sqlite";

/** データベースを共有フォルダへ保存する場合true。 */
input bool databaseUseCommonFolder = true;

/**
 * bool値をログ用文字列へ変換する。
 *
 * @param fromValue 変換対象。
 * @return trueまたはfalse。
 */
string getBooleanText(const bool fromValue) {
    if (fromValue) {
        return "true";
    }

    return "false";
}

/**
 * isBuyを売買方向文字列へ変換する。
 *
 * @param fromIsBuy BUY判定の場合true。
 * @return BUYまたはSELL。
 */
string getDirectionText(const bool fromIsBuy) {
    if (fromIsBuy) {
        return "BUY";
    }

    return "SELL";
}

/**
 * 現行方式と加重方式の票ウェイト定義を検証する。
 *
 * @param fromLogger ロガー。
 * @return 全定義が期待値どおりの場合true。
 */
bool validateVoteWeightProfiles(Logger &fromLogger) {
    int oscillatorCounts[4];
    oscillatorCounts[0] = 3;
    oscillatorCounts[1] = 2;
    oscillatorCounts[2] = -2;
    oscillatorCounts[3] = -3;
    int expectedUniformWeights[4];
    expectedUniformWeights[0] = 1;
    expectedUniformWeights[1] = 1;
    expectedUniformWeights[2] = 1;
    expectedUniformWeights[3] = 1;
    int expectedWeightedWeights[4];
    expectedWeightedWeights[0] = 2;
    expectedWeightedWeights[1] = 1;
    expectedWeightedWeights[2] = 1;
    expectedWeightedWeights[3] = 2;

    for (int i = 0; i < 4; i++) {
        int uniformWeight = CurrencyStrengthCalculationProfile::getVoteWeight(
            CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM,
            oscillatorCounts[i]
        );
        int weightedWeight = CurrencyStrengthCalculationProfile::getVoteWeight(
            CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED,
            oscillatorCounts[i]
        );

        if (uniformWeight != expectedUniformWeights[i]
                || weightedWeight != expectedWeightedWeights[i]) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "vote weight mismatch. oscillatorCount=%d uniform=%d/%d weighted=%d/%d",
                    oscillatorCounts[i],
                    uniformWeight,
                    expectedUniformWeights[i],
                    weightedWeight,
                    expectedWeightedWeights[i]
                )
            );

            return false;
        }
    }

    if (CurrencyStrengthCalculationProfile::getCalculationVersion(
            false,
            CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM
        ) != "pair-direction-closed-v1"
            || CurrencyStrengthCalculationProfile::getCalculationVersion(
                false,
                CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED
            ) != "pair-direction-weighted-closed-v1") {
        fromLogger.error(__FUNCTION__, "calculation version mismatch.");

        return false;
    }

    return true;
}

/**
 * 通貨コードに対応する集計番号を取得する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromCurrencyName 通貨コード。
 * @return 集計番号。見つからない場合は-1。
 */
int findCurrencyIndex(
    CurrencyStrengthCalculator &fromCalculator,
    const string fromCurrencyName
) {
    for (int i = 0; i < fromCalculator.size(); i++) {
        CurrencyStrengthInfo *currencyStrengthInfo = fromCalculator.getInfo(i);

        if (currencyStrengthInfo == NULL) {
            continue;
        }

        if (currencyStrengthInfo.currencyName == fromCurrencyName) {
            return i;
        }
    }

    return -1;
}

/**
 * 全28通貨ペアの実判定が揃うまで集計を再試行する。
 *
 * @param fromOscillatorHandleManager オシレーターハンドル管理クラス。
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromM5BarTime スナップショット基準のM5足開始時刻。
 * @param fromTimeoutSeconds 待機上限秒。
 * @param fromRetryIntervalMilliseconds 再試行間隔ミリ秒。
 * @param fromLogger ロガー。
 * @return 28通貨ペア・196票が揃った場合true。
 */
bool calculateWithRetry(
    OscillatorHandleManager *fromOscillatorHandleManager,
    CurrencyStrengthCalculator &fromCalculator,
    const datetime fromM5BarTime,
    const int fromTimeoutSeconds,
    const int fromRetryIntervalMilliseconds,
    Logger &fromLogger
) {
    uint startTickCount = GetTickCount();
    uint timeoutMilliseconds = (uint)(fromTimeoutSeconds * 1000);
    int attemptCount = 0;

    while (!IsStopped()) {
        attemptCount++;

        bool isCalculated = fromCalculator.calculateAt(
            fromOscillatorHandleManager,
            _Symbol,
            fromM5BarTime
        );

        if (!isCalculated && fromCalculator.hasLastCalculationFatalError()) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "fatal calculation error. attempt=%d",
                    attemptCount
                )
            );

            return false;
        }

        int expectedPairCount = fromCalculator.getExpectedPairCount();
        int expectedVoteCount = expectedPairCount * fromCalculator.getTimeFrameCount();
        int validPairCount = fromCalculator.validPairCount;
        int voteCount = fromCalculator.getPairVoteCount();
        uint elapsedMilliseconds = GetTickCount() - startTickCount;

        if (validPairCount == expectedPairCount
                && voteCount == expectedVoteCount) {
            fromLogger.info(
                __FUNCTION__,
                StringFormat(
                    "all pairs ready. attempt=%d elapsed=%.1f sec pairs=%d votes=%d",
                    attemptCount,
                    (double)elapsedMilliseconds / 1000.0,
                    validPairCount,
                    voteCount
                )
            );

            return true;
        }

        fromLogger.info(
            __FUNCTION__,
            StringFormat(
                "waiting for history and indicators. attempt=%d elapsed=%.1f sec pairs=%d/%d votes=%d/%d",
                attemptCount,
                (double)elapsedMilliseconds / 1000.0,
                validPairCount,
                expectedPairCount,
                voteCount,
                expectedVoteCount
            )
        );

        if (elapsedMilliseconds >= timeoutMilliseconds) {
            break;
        }

        uint remainingMilliseconds = timeoutMilliseconds - elapsedMilliseconds;
        int sleepMilliseconds = fromRetryIntervalMilliseconds;

        if ((uint)sleepMilliseconds > remainingMilliseconds) {
            sleepMilliseconds = (int)remainingMilliseconds;
        }

        if (sleepMilliseconds > 0) {
            Sleep(sleepMilliseconds);
        }
    }

    if (IsStopped()) {
        fromLogger.warn(__FUNCTION__, "script stopped while waiting for data.");
    } else {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "timeout. pairs=%d/%d votes=%d/%d",
                fromCalculator.validPairCount,
                fromCalculator.getExpectedPairCount(),
                fromCalculator.getPairVoteCount(),
                fromCalculator.getExpectedPairCount()
                    * fromCalculator.getTimeFrameCount()
            )
        );
    }

    return false;
}

/**
 * 実際のisBuy判定を通貨ペア単位で出力する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromPrintVoteDetails 1票ごとの詳細を出力する場合true。
 * @param fromLogger ロガー。
 */
void printPairVotes(
    CurrencyStrengthCalculator &fromCalculator,
    const bool fromPrintVoteDetails,
    Logger &fromLogger
) {
    string pairSummary = "";
    string previousCanonicalSymbolName = "";
    int voteCount = fromCalculator.getPairVoteCount();

    for (int i = 0; i < voteCount; i++) {
        CurrencyStrengthPairVote pairVote;

        if (!fromCalculator.getPairVote(i, pairVote)) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("getPairVote failed. voteIndex=%d", i)
            );

            continue;
        }

        if (pairVote.canonicalSymbolName != previousCanonicalSymbolName) {
            if (pairSummary != "") {
                fromLogger.info(__FUNCTION__, pairSummary);
            }

            previousCanonicalSymbolName = pairVote.canonicalSymbolName;
            pairSummary = StringFormat(
                "pairOrder=%d pair=%s resolved=%s",
                pairVote.pairOrder,
                pairVote.canonicalSymbolName,
                pairVote.resolvedSymbolName
            );
        }

        pairSummary += StringFormat(
            " %s=%s(isBuy=%s,oscillatorCount=%s)",
            TimeUtil::convertTimeFrameToString(pairVote.timeFrame),
            getDirectionText(pairVote.isBuy),
            getBooleanText(pairVote.isBuy),
            StringUtil::addSign(pairVote.oscillatorCount)
        );

        if (fromPrintVoteDetails) {
            fromLogger.info(
                __FUNCTION__,
                StringFormat(
                    "vote pair=%s timeFrame=%s barTime=%s isBuy=%s direction=%s oscillatorCount=%s base=%s(%s -> %s) quote=%s(%s -> %s)",
                    pairVote.canonicalSymbolName,
                    TimeUtil::convertTimeFrameToString(pairVote.timeFrame),
                    TimeToString(pairVote.barTime, TIME_DATE | TIME_SECONDS),
                    getBooleanText(pairVote.isBuy),
                    getDirectionText(pairVote.isBuy),
                    StringUtil::addSign(pairVote.oscillatorCount),
                    pairVote.baseCurrency,
                    StringUtil::addSign(pairVote.baseScore),
                    StringUtil::addSign(pairVote.baseScoreAfter),
                    pairVote.quoteCurrency,
                    StringUtil::addSign(0 - pairVote.baseScore),
                    StringUtil::addSign(pairVote.quoteScoreAfter)
                )
            );
        }
    }

    if (pairSummary != "") {
        fromLogger.info(__FUNCTION__, pairSummary);
    }
}

/**
 * 集計できなかった通貨ペアを出力する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromLogger ロガー。
 */
void printMissingPairs(
    CurrencyStrengthCalculator &fromCalculator,
    Logger &fromLogger
) {
    bool completedPairOrders[28];
    SymbolNameInfoAll symbolNameInfoAll;

    for (int i = 0; i < 28; i++) {
        completedPairOrders[i] = false;
    }

    for (int i = 0; i < fromCalculator.getPairVoteCount(); i++) {
        CurrencyStrengthPairVote pairVote;

        if (!fromCalculator.getPairVote(i, pairVote)) {
            continue;
        }

        if (pairVote.pairOrder >= 0 && pairVote.pairOrder < 28) {
            completedPairOrders[pairVote.pairOrder] = true;
        }
    }

    string missingPairs = "";

    for (int i = 0; i < 28; i++) {
        if (completedPairOrders[i]) {
            continue;
        }

        SymbolNameInfo *symbolNameInfo = symbolNameInfoAll.getSymbolNameInfo(i);

        if (symbolNameInfo == NULL) {
            continue;
        }

        if (missingPairs != "") {
            missingPairs += ",";
        }

        missingPairs += symbolNameInfo.symbolName;
    }

    if (missingPairs != "") {
        fromLogger.warn(__FUNCTION__, "missing pairs=" + missingPairs);
    }
}

/**
 * 通貨別の未正規化集計結果を出力する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromLogger ロガー。
 */
void printCurrencyResults(
    CurrencyStrengthCalculator &fromCalculator,
    Logger &fromLogger
) {
    for (int i = 0; i < fromCalculator.size(); i++) {
        CurrencyStrengthInfo *currencyStrengthInfo = fromCalculator.getInfo(i);

        if (currencyStrengthInfo == NULL) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("currency info is NULL. currencyIndex=%d", i)
            );

            continue;
        }

        string resultText = "currency=" + currencyStrengthInfo.currencyName;

        for (int j = 0; j < fromCalculator.getTimeFrameCount(); j++) {
            resultText += StringFormat(
                " %s=%s(samples=%d)",
                TimeUtil::convertTimeFrameToString(fromCalculator.getTimeFrame(j)),
                StringUtil::addSign((int)currencyStrengthInfo.getScore(j)),
                currencyStrengthInfo.getSampleCount(j)
            );
        }

        resultText += StringFormat(
            " long=%.2f(rank=%d) medium=%.2f(rank=%d) short=%.2f(rank=%d) longMedium=%.2f(rank=%d) mediumShort=%.2f(rank=%d)",
            currencyStrengthInfo.getLongTermAverageScore(),
            fromCalculator.getLongTermAverageRank(i),
            currencyStrengthInfo.getMediumTermAverageScore(),
            fromCalculator.getMediumTermAverageRank(i),
            currencyStrengthInfo.getShortTermAverageScore(),
            fromCalculator.getShortTermAverageRank(i),
            currencyStrengthInfo.getLongMediumTermAverageScore(),
            fromCalculator.getLongMediumTermAverageRank(i),
            currencyStrengthInfo.getMediumShortTermAverageScore(),
            fromCalculator.getMediumShortTermAverageRank(i)
        );
        resultText += StringFormat(
            " total=%s(samples=%d)",
            StringUtil::addSign((int)currencyStrengthInfo.getTotalScore()),
            currencyStrengthInfo.getTotalSampleCount()
        );
        fromLogger.info(__FUNCTION__, resultText);
    }

    fromLogger.info(
        __FUNCTION__,
        "pair signal=" + fromCalculator.getPairSignalText()
    );
}

/**
 * 28通貨ペア・196票の内容と累積値を検証する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromLogger ロガー。
 * @return 全票が期待値どおりの場合true。
 */
bool validatePairVotes(
    CurrencyStrengthCalculator &fromCalculator,
    Logger &fromLogger
) {
    bool isValid = true;
    int timeFrameCount = fromCalculator.getTimeFrameCount();
    int expectedPairCount = fromCalculator.getExpectedPairCount();
    int expectedVoteCount = expectedPairCount * timeFrameCount;
    int currencyCount = fromCalculator.size();
    int runningScores[8][7];
    int runningSampleCounts[8][7];
    SymbolNameInfoAll symbolNameInfoAll;

    if (expectedPairCount != 28
            || timeFrameCount != 7
            || currencyCount != 8) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "definition count mismatch. expectedPairs=%d timeFrames=%d currencies=%d",
                expectedPairCount,
                timeFrameCount,
                currencyCount
            )
        );

        return false;
    }

    if (fromCalculator.validPairCount != expectedPairCount
            || fromCalculator.getPairVoteCount() != expectedVoteCount) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "result count mismatch. validPairs=%d/%d votes=%d/%d",
                fromCalculator.validPairCount,
                expectedPairCount,
                fromCalculator.getPairVoteCount(),
                expectedVoteCount
            )
        );

        return false;
    }

    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < timeFrameCount; j++) {
            runningScores[i][j] = 0;
            runningSampleCounts[i][j] = 0;
        }
    }

    for (int i = 0; i < fromCalculator.getPairVoteCount(); i++) {
        CurrencyStrengthPairVote pairVote;

        if (!fromCalculator.getPairVote(i, pairVote)) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("getPairVote failed. voteIndex=%d", i)
            );
            isValid = false;

            continue;
        }

        int expectedPairOrder = i / timeFrameCount;
        int expectedTimeFrameOrder = i % timeFrameCount;
        SymbolNameInfo *expectedSymbolNameInfo =
            symbolNameInfoAll.getSymbolNameInfo(expectedPairOrder);

        if (pairVote.pairOrder != expectedPairOrder
                || pairVote.timeFrameOrder != expectedTimeFrameOrder) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "vote order mismatch. voteIndex=%d pairOrder=%d/%d timeFrameOrder=%d/%d",
                    i,
                    pairVote.pairOrder,
                    expectedPairOrder,
                    pairVote.timeFrameOrder,
                    expectedTimeFrameOrder
                )
            );
            isValid = false;
        }

        if (expectedSymbolNameInfo == NULL
                || pairVote.canonicalSymbolName != expectedSymbolNameInfo.symbolName) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "canonical symbol mismatch. voteIndex=%d canonical=%s",
                    i,
                    pairVote.canonicalSymbolName
                )
            );
            isValid = false;
        }

        if (pairVote.timeFrame != fromCalculator.getTimeFrame(expectedTimeFrameOrder)
                || pairVote.barTime <= 0
                || StringLen(pairVote.resolvedSymbolName) == 0) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "market data mismatch. voteIndex=%d resolved=%s timeFrame=%s barTime=%s",
                    i,
                    pairVote.resolvedSymbolName,
                    TimeUtil::convertTimeFrameToString(pairVote.timeFrame),
                    TimeToString(pairVote.barTime, TIME_DATE | TIME_SECONDS)
                )
            );
            isValid = false;
        }

        string expectedBaseCurrency = "";
        string expectedQuoteCurrency = "";

        if (!StringUtil::splitCurrencyPairName(
                pairVote.canonicalSymbolName,
                expectedBaseCurrency,
                expectedQuoteCurrency
            )
                || pairVote.baseCurrency != expectedBaseCurrency
                || pairVote.quoteCurrency != expectedQuoteCurrency) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "currency split mismatch. voteIndex=%d pair=%s base=%s quote=%s",
                    i,
                    pairVote.canonicalSymbolName,
                    pairVote.baseCurrency,
                    pairVote.quoteCurrency
                )
            );
            isValid = false;
        }

        if (StringLen(pairVote.resolvedSymbolName) > 0) {
            string resolvedBaseCurrency = "";
            string resolvedQuoteCurrency = "";
            bool isResolvedBaseCurrencyRead = SymbolInfoString(
                pairVote.resolvedSymbolName,
                SYMBOL_CURRENCY_BASE,
                resolvedBaseCurrency
            );
            bool isResolvedQuoteCurrencyRead = SymbolInfoString(
                pairVote.resolvedSymbolName,
                SYMBOL_CURRENCY_PROFIT,
                resolvedQuoteCurrency
            );

            if (!isResolvedBaseCurrencyRead
                    || !isResolvedQuoteCurrencyRead
                    || resolvedBaseCurrency != expectedBaseCurrency
                    || resolvedQuoteCurrency != expectedQuoteCurrency) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "resolved symbol currency mismatch. voteIndex=%d pair=%s resolved=%s base=%s/%s quote=%s/%s",
                        i,
                        pairVote.canonicalSymbolName,
                        pairVote.resolvedSymbolName,
                        resolvedBaseCurrency,
                        expectedBaseCurrency,
                        resolvedQuoteCurrency,
                        expectedQuoteCurrency
                    )
                );
                isValid = false;
            }
        }

        int expectedVoteWeight =
            CurrencyStrengthCalculationProfile::getVoteWeight(
                fromCalculator.getVoteWeightMode(),
                pairVote.oscillatorCount
            );
        int expectedBaseScore = 0 - expectedVoteWeight;

        if (pairVote.isBuy) {
            expectedBaseScore = expectedVoteWeight;
        }

        if (pairVote.voteWeight != expectedVoteWeight
                || pairVote.baseScore != expectedBaseScore) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "base score mismatch. voteIndex=%d isBuy=%s weight=%d/%d baseScore=%d/%d",
                    i,
                    getBooleanText(pairVote.isBuy),
                    pairVote.voteWeight,
                    expectedVoteWeight,
                    pairVote.baseScore,
                    expectedBaseScore
                )
            );
            isValid = false;
        }

        bool isOscillatorCountValid = false;

        if (pairVote.isBuy
                && (pairVote.oscillatorCount == 2
                    || pairVote.oscillatorCount == 3)) {
            isOscillatorCountValid = true;
        }

        if (!pairVote.isBuy
                && (pairVote.oscillatorCount == -3
                    || pairVote.oscillatorCount == -2)) {
            isOscillatorCountValid = true;
        }

        if (!isOscillatorCountValid) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "oscillator count mismatch. voteIndex=%d isBuy=%s oscillatorCount=%d",
                    i,
                    getBooleanText(pairVote.isBuy),
                    pairVote.oscillatorCount
                )
            );
            isValid = false;
        }

        int baseCurrencyIndex = findCurrencyIndex(
            fromCalculator,
            pairVote.baseCurrency
        );
        int quoteCurrencyIndex = findCurrencyIndex(
            fromCalculator,
            pairVote.quoteCurrency
        );

        if (baseCurrencyIndex < 0 || quoteCurrencyIndex < 0
                || expectedTimeFrameOrder < 0
                || expectedTimeFrameOrder >= timeFrameCount) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "currency index mismatch. voteIndex=%d baseIndex=%d quoteIndex=%d timeFrameOrder=%d",
                    i,
                    baseCurrencyIndex,
                    quoteCurrencyIndex,
                    expectedTimeFrameOrder
                )
            );
            isValid = false;

            continue;
        }

        runningScores[baseCurrencyIndex][expectedTimeFrameOrder] +=
            pairVote.baseScore;
        runningScores[quoteCurrencyIndex][expectedTimeFrameOrder] +=
            0 - pairVote.baseScore;
        runningSampleCounts[baseCurrencyIndex][expectedTimeFrameOrder]++;
        runningSampleCounts[quoteCurrencyIndex][expectedTimeFrameOrder]++;

        if (pairVote.baseScoreAfter
                    != runningScores[baseCurrencyIndex][expectedTimeFrameOrder]
                || pairVote.quoteScoreAfter
                    != runningScores[quoteCurrencyIndex][expectedTimeFrameOrder]) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "running score mismatch. voteIndex=%d baseAfter=%d/%d quoteAfter=%d/%d",
                    i,
                    pairVote.baseScoreAfter,
                    runningScores[baseCurrencyIndex][expectedTimeFrameOrder],
                    pairVote.quoteScoreAfter,
                    runningScores[quoteCurrencyIndex][expectedTimeFrameOrder]
                )
            );
            isValid = false;
        }
    }

    for (int i = 0; i < currencyCount; i++) {
        CurrencyStrengthInfo *currencyStrengthInfo = fromCalculator.getInfo(i);

        if (currencyStrengthInfo == NULL) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("currency info is NULL. currencyIndex=%d", i)
            );
            isValid = false;

            continue;
        }

        for (int j = 0; j < timeFrameCount; j++) {
            if ((int)currencyStrengthInfo.getScore(j) != runningScores[i][j]
                    || currencyStrengthInfo.getSampleCount(j)
                        != runningSampleCounts[i][j]) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "recalculation mismatch. currency=%s timeFrame=%s score=%d/%d samples=%d/%d",
                        currencyStrengthInfo.currencyName,
                        TimeUtil::convertTimeFrameToString(
                            fromCalculator.getTimeFrame(j)
                        ),
                        (int)currencyStrengthInfo.getScore(j),
                        runningScores[i][j],
                        currencyStrengthInfo.getSampleCount(j),
                        runningSampleCounts[i][j]
                    )
                );
                isValid = false;
            }
        }
    }

    return isValid;
}

/**
 * 通貨別集計の票数とゼロサムを検証する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromLogger ロガー。
 * @return 全通貨の集計値が期待どおりの場合true。
 */
bool validateCurrencyResults(
    CurrencyStrengthCalculator &fromCalculator,
    Logger &fromLogger
) {
    if (fromCalculator.getTimeFrameCount() != 7
            || fromCalculator.size() != 8) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "definition count mismatch. timeFrames=%d currencies=%d",
                fromCalculator.getTimeFrameCount(),
                fromCalculator.size()
            )
        );

        return false;
    }

    bool isValid = true;
    int totalScore = 0;
    int totalSampleCount = 0;
    double longTermAverageScoreTotal = 0.0;
    double mediumTermAverageScoreTotal = 0.0;
    double shortTermAverageScoreTotal = 0.0;
    double longMediumTermAverageScoreTotal = 0.0;
    double mediumShortTermAverageScoreTotal = 0.0;
    int timeFrameScores[7];

    for (int j = 0; j < fromCalculator.getTimeFrameCount(); j++) {
        timeFrameScores[j] = 0;
    }

    for (int i = 0; i < fromCalculator.size(); i++) {
        CurrencyStrengthInfo *currencyStrengthInfo = fromCalculator.getInfo(i);

        if (currencyStrengthInfo == NULL) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat("currency info is NULL. currencyIndex=%d", i)
            );
            isValid = false;

            continue;
        }

        int calculatedTotalScore = 0;
        int calculatedTotalSampleCount = 0;

        for (int j = 0; j < fromCalculator.getTimeFrameCount(); j++) {
            int score = (int)currencyStrengthInfo.getScore(j);
            int sampleCount = currencyStrengthInfo.getSampleCount(j);
            calculatedTotalScore += score;
            calculatedTotalSampleCount += sampleCount;
            timeFrameScores[j] += score;

            if (sampleCount != 7) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "sample count mismatch. currency=%s timeFrame=%s samples=%d/7",
                        currencyStrengthInfo.currencyName,
                        TimeUtil::convertTimeFrameToString(
                            fromCalculator.getTimeFrame(j)
                        ),
                        sampleCount
                    )
                );
                isValid = false;
            }
        }

        double expectedLongTermAverageScore = (
            currencyStrengthInfo.getScore(0)
            + currencyStrengthInfo.getScore(1)
            + currencyStrengthInfo.getScore(2)
        ) / 3.0;
        double expectedMediumTermAverageScore = (
            currencyStrengthInfo.getScore(2)
            + currencyStrengthInfo.getScore(3)
            + currencyStrengthInfo.getScore(4)
        ) / 3.0;
        double expectedShortTermAverageScore = (
            currencyStrengthInfo.getScore(4)
            + currencyStrengthInfo.getScore(5)
            + currencyStrengthInfo.getScore(6)
        ) / 3.0;
        double expectedLongMediumTermAverageScore = (
            currencyStrengthInfo.getScore(0)
            + currencyStrengthInfo.getScore(1)
            + currencyStrengthInfo.getScore(2)
            + currencyStrengthInfo.getScore(3)
            + currencyStrengthInfo.getScore(4)
        ) / 5.0;
        double expectedMediumShortTermAverageScore = (
            currencyStrengthInfo.getScore(2)
            + currencyStrengthInfo.getScore(3)
            + currencyStrengthInfo.getScore(4)
            + currencyStrengthInfo.getScore(5)
            + currencyStrengthInfo.getScore(6)
        ) / 5.0;
        double longTermAverageScore =
            currencyStrengthInfo.getLongTermAverageScore();
        double mediumTermAverageScore =
            currencyStrengthInfo.getMediumTermAverageScore();
        double shortTermAverageScore =
            currencyStrengthInfo.getShortTermAverageScore();
        double longMediumTermAverageScore =
            currencyStrengthInfo.getLongMediumTermAverageScore();
        double mediumShortTermAverageScore =
            currencyStrengthInfo.getMediumShortTermAverageScore();
        int expectedLongTermAverageRank = 1;
        int expectedMediumTermAverageRank = 1;
        int expectedShortTermAverageRank = 1;
        int expectedLongMediumTermAverageRank = 1;
        int expectedMediumShortTermAverageRank = 1;

        for (int j = 0; j < fromCalculator.size(); j++) {
            if (j == i) {
                continue;
            }

            CurrencyStrengthInfo *otherInfo = fromCalculator.getInfo(j);

            if (otherInfo == NULL) {
                continue;
            }

            if (otherInfo.getLongTermAverageScore()
                    - longTermAverageScore > 0.000001) {
                expectedLongTermAverageRank++;
            }

            if (otherInfo.getMediumTermAverageScore()
                    - mediumTermAverageScore > 0.000001) {
                expectedMediumTermAverageRank++;
            }

            if (otherInfo.getShortTermAverageScore()
                    - shortTermAverageScore > 0.000001) {
                expectedShortTermAverageRank++;
            }

            if (otherInfo.getLongMediumTermAverageScore()
                    - longMediumTermAverageScore > 0.000001) {
                expectedLongMediumTermAverageRank++;
            }

            if (otherInfo.getMediumShortTermAverageScore()
                    - mediumShortTermAverageScore > 0.000001) {
                expectedMediumShortTermAverageRank++;
            }
        }

        int longTermAverageRank = fromCalculator.getLongTermAverageRank(i);
        int mediumTermAverageRank = fromCalculator.getMediumTermAverageRank(i);
        int shortTermAverageRank = fromCalculator.getShortTermAverageRank(i);
        int longMediumTermAverageRank =
            fromCalculator.getLongMediumTermAverageRank(i);
        int mediumShortTermAverageRank =
            fromCalculator.getMediumShortTermAverageRank(i);

        if (MathAbs(
                longTermAverageScore - expectedLongTermAverageScore
            ) > 0.000001
                || MathAbs(
                    mediumTermAverageScore - expectedMediumTermAverageScore
                ) > 0.000001
                || MathAbs(
                    shortTermAverageScore - expectedShortTermAverageScore
                ) > 0.000001
                || MathAbs(
                    longMediumTermAverageScore
                    - expectedLongMediumTermAverageScore
                ) > 0.000001
                || MathAbs(
                    mediumShortTermAverageScore
                    - expectedMediumShortTermAverageScore
                ) > 0.000001) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "average score mismatch. currency=%s long=%.8f/%.8f medium=%.8f/%.8f short=%.8f/%.8f longMedium=%.8f/%.8f mediumShort=%.8f/%.8f",
                    currencyStrengthInfo.currencyName,
                    longTermAverageScore,
                    expectedLongTermAverageScore,
                    mediumTermAverageScore,
                    expectedMediumTermAverageScore,
                    shortTermAverageScore,
                    expectedShortTermAverageScore,
                    longMediumTermAverageScore,
                    expectedLongMediumTermAverageScore,
                    mediumShortTermAverageScore,
                    expectedMediumShortTermAverageScore
                )
            );
            isValid = false;
        }

        if (longTermAverageRank != expectedLongTermAverageRank
                || mediumTermAverageRank != expectedMediumTermAverageRank
                || shortTermAverageRank != expectedShortTermAverageRank
                || longMediumTermAverageRank
                    != expectedLongMediumTermAverageRank
                || mediumShortTermAverageRank
                    != expectedMediumShortTermAverageRank
                || longTermAverageRank < 1
                || longTermAverageRank > fromCalculator.size()
                || mediumTermAverageRank < 1
                || mediumTermAverageRank > fromCalculator.size()
                || shortTermAverageRank < 1
                || shortTermAverageRank > fromCalculator.size()
                || longMediumTermAverageRank < 1
                || longMediumTermAverageRank > fromCalculator.size()
                || mediumShortTermAverageRank < 1
                || mediumShortTermAverageRank > fromCalculator.size()) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "average rank mismatch. currency=%s long=%d/%d medium=%d/%d short=%d/%d longMedium=%d/%d mediumShort=%d/%d",
                    currencyStrengthInfo.currencyName,
                    longTermAverageRank,
                    expectedLongTermAverageRank,
                    mediumTermAverageRank,
                    expectedMediumTermAverageRank,
                    shortTermAverageRank,
                    expectedShortTermAverageRank,
                    longMediumTermAverageRank,
                    expectedLongMediumTermAverageRank,
                    mediumShortTermAverageRank,
                    expectedMediumShortTermAverageRank
                )
            );
            isValid = false;
        }

        longTermAverageScoreTotal += longTermAverageScore;
        mediumTermAverageScoreTotal += mediumTermAverageScore;
        shortTermAverageScoreTotal += shortTermAverageScore;
        longMediumTermAverageScoreTotal += longMediumTermAverageScore;
        mediumShortTermAverageScoreTotal += mediumShortTermAverageScore;

        if ((int)currencyStrengthInfo.getTotalScore() != calculatedTotalScore
                || currencyStrengthInfo.getTotalSampleCount()
                    != calculatedTotalSampleCount
                || calculatedTotalSampleCount != 49) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "currency total mismatch. currency=%s score=%d/%d samples=%d/%d",
                    currencyStrengthInfo.currencyName,
                    (int)currencyStrengthInfo.getTotalScore(),
                    calculatedTotalScore,
                    currencyStrengthInfo.getTotalSampleCount(),
                    49
                )
            );
            isValid = false;
        }

        totalScore += calculatedTotalScore;
        totalSampleCount += calculatedTotalSampleCount;
    }

    for (int j = 0; j < fromCalculator.getTimeFrameCount(); j++) {
        if (timeFrameScores[j] != 0) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "time frame score is not zero. timeFrame=%s score=%d",
                    TimeUtil::convertTimeFrameToString(
                        fromCalculator.getTimeFrame(j)
                    ),
                    timeFrameScores[j]
                )
            );
            isValid = false;
        }
    }

    if (totalScore != 0 || totalSampleCount != 392) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "all currency total mismatch. score=%d/0 samples=%d/392",
                totalScore,
                totalSampleCount
            )
        );
        isValid = false;
    }

    if (MathAbs(longTermAverageScoreTotal) > 0.000001
            || MathAbs(mediumTermAverageScoreTotal) > 0.000001
            || MathAbs(shortTermAverageScoreTotal) > 0.000001
            || MathAbs(longMediumTermAverageScoreTotal) > 0.000001
            || MathAbs(mediumShortTermAverageScoreTotal) > 0.000001) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "all currency average score is not zero. long=%.8f medium=%.8f short=%.8f longMedium=%.8f mediumShort=%.8f",
                longTermAverageScoreTotal,
                mediumTermAverageScoreTotal,
                shortTermAverageScoreTotal,
                longMediumTermAverageScoreTotal,
                mediumShortTermAverageScoreTotal
            )
        );
        isValid = false;
    }

    return isValid;
}

/**
 * 検証済みの実判定結果をデータベースへ保存する。
 *
 * @param fromCalculator 通貨強弱計算クラス。
 * @param fromM5BarTime スナップショット基準のM5足開始時刻。
 * @param fromLogger ロガー。
 * @return スナップショットを保存できた場合true。
 */
bool saveDatabaseSnapshot(
    CurrencyStrengthCalculator &fromCalculator,
    const datetime fromM5BarTime,
    Logger &fromLogger
) {
    datetime calculatedAt = TimeCurrent();

    if (calculatedAt <= 0) {
        calculatedAt = TimeLocal();
    }

    if (calculatedAt <= 0 || fromM5BarTime <= 0) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "invalid snapshot time. calculatedAt=%I64d m5BarTime=%I64d",
                (long)calculatedAt,
                (long)fromM5BarTime
            )
        );

        return false;
    }

    SqliteDatabase database(
        databaseFileName,
        databaseUseCommonFolder
    );

    if (!database.open()) {
        fromLogger.error(__FUNCTION__, "database open failed.");

        return false;
    }

    CurrencyStrengthRunDao runDao(database.getHandle());
    CurrencyStrengthPairVoteDao pairVoteDao(database.getHandle());
    CurrencyStrengthResultDao resultDao(database.getHandle());
    CurrencyStrengthPersistenceService persistenceService(
        database.getHandle(),
        GetPointer(runDao),
        GetPointer(pairVoteDao),
        GetPointer(resultDao)
    );

    if (!persistenceService.createTables()) {
        fromLogger.error(__FUNCTION__, "database object creation failed.");
        database.close();

        return false;
    }

    bool isSaved = persistenceService.save(
        calculatedAt,
        fromM5BarTime,
        CurrencyStrengthCalculationProfile::getCalculationVersion(
            false,
            fromCalculator.getVoteWeightMode()
        ),
        "LIVE",
        AccountInfoString(ACCOUNT_SERVER),
        AccountInfoInteger(ACCOUNT_LOGIN),
        ChartID(),
        GetPointer(fromCalculator)
    );
    database.close();

    if (!isSaved) {
        fromLogger.error(__FUNCTION__, "database snapshot save failed.");

        return false;
    }

    fromLogger.info(
        __FUNCTION__,
        StringFormat(
            "database snapshot saved. fileName=%s common=%s m5BarTime=%s",
            databaseFileName,
            getBooleanText(databaseUseCommonFolder),
            TimeToString(fromM5BarTime, TIME_DATE | TIME_SECONDS)
        )
    );

    return true;
}

/**
 * 確定H1票の必要本数、同値、全会一致、多数決を固定価格列で検証する。
 *
 * @param fromLogger ロガー。
 * @return 固定価格列の票がすべて期待どおりの場合true。
 */
bool validateClosedH1Votes(Logger &fromLogger) {
    int requiredBars = CurrencyStrengthClosedH1Vote::getRequiredBarCount();
    MqlRates rates[];
    int vote = 0;
    if (requiredBars != 29 || ArrayResize(rates, requiredBars) != requiredBars) {
        fromLogger.error(__FUNCTION__, "closed H1 vote history length mismatch");

        return false;
    }

    int previousCloses[] = {150, 150, 150, 120, 180, 150};
    int lastCloses[] = {150, 190, 110, 172, 128, 150};
    int expectedVotes[] = {3, 3, -3, 2, -2, 3};
    for (int i = 0; i < ArraySize(expectedVotes); i++) {
        bool zeroRange = i == ArraySize(expectedVotes) - 1;
        for (int j = 0; j < requiredBars; j++) {
            rates[j].time = D'2026.11.01 00:00' + j * 3600;
            rates[j].open = 150;
            rates[j].close = 150;
            rates[j].high = 200;
            rates[j].low = 100;
            if (zeroRange) {
                rates[j].high = 150;
                rates[j].low = 150;
            }
        }

        rates[requiredBars - 2].close = previousCloses[i];
        rates[requiredBars - 1].close = lastCloses[i];
        if (!CurrencyStrengthClosedH1Vote::calculate(rates, vote) || vote != expectedVotes[i]) {
            fromLogger.error(__FUNCTION__, StringFormat(
                "closed H1 vote mismatch. case=%d vote=%d expected=%d", i, vote, expectedVotes[i]
            ));

            return false;
        }
    }

    rates[requiredBars - 1].time = rates[requiredBars - 2].time;
    if (CurrencyStrengthClosedH1Vote::calculate(rates, vote)) {
        fromLogger.error(__FUNCTION__, "closed H1 vote accepted duplicate bar times");

        return false;
    }

    if (ArrayResize(rates, requiredBars - 1) != requiredBars - 1
            || CurrencyStrengthClosedH1Vote::calculate(rates, vote)) {
        fromLogger.error(__FUNCTION__, "closed H1 vote accepted insufficient history");

        return false;
    }

    return true;
}

/**
 * 28通貨ペアの実isBuy判定動作確認を実行する。
 */
void OnStart() {
    Logger logger(LOG_INFO);

    if (Util::isStrategyTester()) {
        logger.error(
            __FUNCTION__,
            "Run this script on an online chart, not in Strategy Tester."
        );

        return;
    }

    if (timeoutSeconds <= 0
            || retryIntervalMilliseconds <= 0
            || !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(
                voteWeightMode
            )) {
        logger.error(
            __FUNCTION__,
            StringFormat(
                "invalid inputs. timeoutSeconds=%d retryIntervalMilliseconds=%d",
                timeoutSeconds,
                retryIntervalMilliseconds
            )
        );

        return;
    }

    if (!validateVoteWeightProfiles(logger) || !validateClosedH1Votes(logger)) {
        logger.error(
            __FUNCTION__,
            "Currency strength calculation smoke test FAILED: vote profiles."
        );

        return;
    }

    if (databaseEnabled && StringLen(databaseFileName) == 0) {
        logger.error(__FUNCTION__, "databaseFileName is empty.");

        return;
    }

    if (!TerminalInfoInteger(TERMINAL_CONNECTED)) {
        logger.error(
            __FUNCTION__,
            "Terminal is not connected. Connect to the broker before running."
        );

        return;
    }

    datetime m5BarTime = iTime(_Symbol, PERIOD_M5, 0);

    if (m5BarTime <= 0) {
        logger.error(__FUNCTION__, "current M5 bar time is unavailable.");

        return;
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Currency strength calculation smoke test started. mode=%s closed bars before m5BarTime=%s.",
            CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                voteWeightMode
            ),
            TimeToString(m5BarTime, TIME_DATE | TIME_SECONDS)
        )
    );

    OscillatorHandleManager oscillatorHandleManager(PERIOD_M15);
    CurrencyStrengthCalculator calculator(voteWeightMode);

    if (calculator.getLongTermAverageRank(0) != 0
            || calculator.getMediumTermAverageRank(0) != 0
            || calculator.getShortTermAverageRank(0) != 0
            || calculator.getLongMediumTermAverageRank(0) != 0
            || calculator.getMediumShortTermAverageRank(0) != 0) {
        logger.error(
            __FUNCTION__,
            "Currency strength calculation smoke test FAILED: incomplete ranks must be zero."
        );

        return;
    }

    bool isComplete = calculateWithRetry(
        GetPointer(oscillatorHandleManager),
        calculator,
        m5BarTime,
        timeoutSeconds,
        retryIntervalMilliseconds,
        logger
    );

    printPairVotes(calculator, printVoteDetails, logger);
    printCurrencyResults(calculator, logger);

    if (!isComplete) {
        printMissingPairs(calculator, logger);
        logger.error(
            __FUNCTION__,
            "Currency strength calculation smoke test FAILED: all 28 pairs were not ready."
        );

        return;
    }

    bool arePairVotesValid = validatePairVotes(calculator, logger);
    bool areCurrencyResultsValid = validateCurrencyResults(calculator, logger);

    if (!arePairVotesValid || !areCurrencyResultsValid) {
        logger.error(
            __FUNCTION__,
            "Currency strength calculation smoke test FAILED: validation error."
        );

        return;
    }

    string databaseStatus = "SKIPPED";

    if (databaseEnabled) {
        CommonFilePaths::prepareSmoke(databaseUseCommonFolder);

        if (!saveDatabaseSnapshot(calculator, m5BarTime, logger)) {
            logger.error(
                __FUNCTION__,
                "Currency strength calculation smoke test FAILED: database save error."
            );

            return;
        }

        databaseStatus = "SAVED";
    }

    logger.info(
        __FUNCTION__,
        StringFormat(
            "Currency strength calculation smoke test PASSED. pairs=%d votes=%d currencies=%d database=%s",
            calculator.validPairCount,
            calculator.getPairVoteCount(),
            calculator.size(),
            databaseStatus
        )
    );
}
