//+------------------------------------------------------------------+
//|                                 CurrencyStrengthElliotTester.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_TESTER_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_TESTER_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotSnapshot.mqh>

/**
 * テスターの履歴準備、M5ごとの集計と再試行。
 */
class CurrencyStrengthElliotTester {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState,
            CurrencyStrengthElliotSnapshot &fromSnapshot) {
        this.state = GetPointer(fromState);
        this.snapshot = GetPointer(fromSnapshot);
    }

    /**
     * テスターの未処理M5スナップショットを古い順に保存する。
     */
    void processTesterSnapshots() {
        datetime currentM5BarTime = iTime(_Symbol, PERIOD_M5, 0);

        if (currentM5BarTime <= 0) {
            return;
        }

        if (currentM5BarTime == state.lastTesterAttemptM5BarTime) {
            return;
        }

        state.lastTesterAttemptM5BarTime = currentM5BarTime;

        if (!isTesterHistoryWarmUpReady(currentM5BarTime)) {
            return;
        }

        if (state.config.databaseEnabled
                && state.config.databaseSaveStartTime > 0
                && currentM5BarTime < state.config.databaseSaveStartTime) {
            prepareTesterWarmUp(currentM5BarTime);

            return;
        }

        if (state.firstTargetM5BarTime <= 0) {
            state.firstTargetM5BarTime = currentM5BarTime;
            state.logger.info(
                __FUNCTION__,
                StringFormat(
                    "tester snapshot processing started. firstM5=%s warmUpPreparedAt=%s",
                    TimeToString(
                        state.firstTargetM5BarTime,
                        TIME_DATE | TIME_MINUTES
                    ),
                    getOptionalTimeText(state.testerWarmUpPreparedAt, "NONE")
                )
            );
        }

        int startShift = -1;

        if (state.lastProcessedM5BarTime > 0) {
            int lastProcessedShift = iBarShift(
                _Symbol,
                PERIOD_M5,
                state.lastProcessedM5BarTime,
                true
            );

            if (lastProcessedShift > 0) {
                startShift = lastProcessedShift - 1;
            }
        } else {
            startShift = iBarShift(
                _Symbol,
                PERIOD_M5,
                state.firstTargetM5BarTime,
                true
            );
        }

        for (int i = startShift; i >= 0; i--) {
            datetime targetM5BarTime = iTime(_Symbol, PERIOD_M5, i);

            if (targetM5BarTime <= 0) {
                break;
            }

            CurrencyStrengthExecutionStatus executionStatus = snapshot.execute(
                targetM5BarTime
            );

            if (executionStatus != currencyStrengthExecutionSucceeded) {
                state.pendingTesterM5BarTime = targetM5BarTime;

                if (executionStatus == currencyStrengthExecutionNotReady
                        && i > 0) {
                    logTesterSnapshotRetryWait(targetM5BarTime);
                }

                break;
            }

            if (state.pendingTesterM5BarTime == targetM5BarTime) {
                state.pendingTesterM5BarTime = 0;
            }

            state.lastProcessedM5BarTime = targetM5BarTime;
        }
    }

    /**
     * テスター集計の終了サマリーを出力する。
     */
    void logTesterSnapshotSummary() {
        string retryReason = state.lastRetryPreparationFailureReason;

        if (retryReason == "") {
            retryReason = "NONE";
        }

        state.logger.info(
            __FUNCTION__,
            StringFormat(
                "tester snapshot summary. persisted=%d retryWaits=%d lastProcessedM5=%s pendingM5=%s warmUpPreparedAt=%s lastRetryReason=%s",
                state.testerPersistedSnapshotCount,
                state.testerRetryWaitCount,
                getOptionalTimeText(state.lastProcessedM5BarTime, "NONE"),
                getOptionalTimeText(state.pendingTesterM5BarTime, "NONE"),
                getOptionalTimeText(state.testerWarmUpPreparedAt, "NONE"),
                retryReason
            )
        );
    }

    /**
     * 0を任意の代替文字列として日時を表示する。
     *
     * @param fromTime 表示対象日時。
     * @param fromEmptyText 日時が0の場合の表示文字列。
     * @return 日時または代替文字列。
     */
    string getOptionalTimeText(
        const datetime fromTime,
        const string fromEmptyText
    ) {
        if (fromTime <= 0) {
            return fromEmptyText;
        }

        return TimeToString(fromTime, TIME_DATE | TIME_MINUTES);
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 確定票の準備、集計と候補パネルへの反映。 */
    CurrencyStrengthElliotSnapshot *snapshot;

    /**
     * 時間足ごとのテスター履歴ウォームアップ必要本数を取得する。
     *
     * @param fromTimeFrame 判定対象の時間足。
     * @return ウォームアップに必要な価格バー数。
     */
    int getRequiredTesterHistoryWarmUpBars(
        const ENUM_TIMEFRAMES fromTimeFrame
    ) {
        if (fromTimeFrame == PERIOD_MN1) {
            return testerMonthlyHistoryWarmUpBars;
        }

        return testerStandardHistoryWarmUpBars;
    }

    /**
     * テスター基準シンボルの集計対象系列をM5から上位足の順に同期する。
     *
     * @return 全集計対象系列が同期済みの場合true。
     */
    bool isTesterHistorySeriesSynchronized() {
        if (state.calculator == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES unsynchronizedTimeFrames[];
        int timeFrameCount = state.calculator.getTimeFrameCount();
        int unsynchronizedCount = 0;

        ArrayResize(unsynchronizedTimeFrames, 0);

        // Open Pricesでは基準シンボルもM5から上位足の順に参照する。
        for (int i = timeFrameCount - 1; i >= 0; i--) {
            ENUM_TIMEFRAMES timeFrame =
                state.calculator.getTimeFrame(i);

            if (WarmUpSeriesUtil::isSeriesSynchronized(
                    _Symbol,
                    timeFrame
                )) {
                continue;
            }

            if (ArrayResize(
                unsynchronizedTimeFrames,
                unsynchronizedCount + 1
            ) != unsynchronizedCount + 1) {
                return false;
            }

            unsynchronizedTimeFrames[unsynchronizedCount] = timeFrame;
            unsynchronizedCount++;
        }

        if (unsynchronizedCount <= 0) {
            return true;
        }

        WarmUpSeriesUtil::warmUp(
            _Symbol,
            unsynchronizedTimeFrames,
            testerStandardHistoryWarmUpBars
        );

        return false;
    }

    /**
     * テスター基準シンボルの全集計対象時間足に必要な価格バー数があるか判定する。
     *
     * 全時間足で最も低い達成率を進捗率とし、変化した場合だけINFOへ
     * 出力する。全28ペアの系列とストキャスハンドルの準備完了は、
     * 履歴到達後の既存リソースウォームアップと再試行へ委ねる。
     *
     * @param fromM5BarTime 現在のテスターM5足開始時刻。
     * @return 基準シンボルの価格バー数が十分な場合true。
     */
    bool isTesterHistoryWarmUpReady(const datetime fromM5BarTime) {
        if (!Util::isStrategyTester()) {
            return true;
        }

        if (state.calculator == NULL
                || !isTesterHistorySeriesSynchronized()) {
            return false;
        }

        int timeFrameCount = state.calculator.getTimeFrameCount();

        if (timeFrameCount <= 0) {
            return false;
        }

        HistoryWarmUpResult progress;
        progress.reset();
        string insufficientDetails = "";
        string allBarDetails = "";

        // Open Pricesの初回参照制約に合わせ、M5から上位足の順に判定する。
        for (int i = timeFrameCount - 1; i >= 0; i--) {
            ENUM_TIMEFRAMES timeFrame =
                state.calculator.getTimeFrame(i);
            int requiredBars = getRequiredTesterHistoryWarmUpBars(timeFrame);
            int availableBars = Bars(_Symbol, timeFrame);
            progress.record(timeFrame, availableBars, requiredBars);

            if (allBarDetails != "") {
                allBarDetails += ", ";
            }

            allBarDetails += StringFormat(
                "%s:%d/%d",
                TimeUtil::convertTimeFrameToString(timeFrame),
                availableBars,
                requiredBars
            );

            if (availableBars >= requiredBars) {
                continue;
            }

            if (insufficientDetails != "") {
                insufficientDetails += ", ";
            }

            insufficientDetails += StringFormat(
                "%s:%d/%d",
                TimeUtil::convertTimeFrameToString(timeFrame),
                availableBars,
                requiredBars
            );
        }

        int overallProgress = progress.getOverallProgress();
        if (overallProgress != state.lastTesterHistoryWarmUpProgress) {
            if (progress.isReady) {
                state.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester currency strength history warm-up completed. simulatedTime=%s referenceSymbol=%s progress=100%% bars=%s",
                        TimeToString(
                            fromM5BarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        _Symbol,
                        allBarDetails
                    )
                );
            } else {
                state.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester currency strength history warm-up progress. simulatedTime=%s referenceSymbol=%s progress=%d%% bottleneck=%s bars=%d/%d insufficient=%s",
                        TimeToString(
                            fromM5BarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        _Symbol,
                        overallProgress,
                        TimeUtil::convertTimeFrameToString(
                            progress.bottleneckTimeFrame
                        ),
                        progress.availableBars,
                        progress.requiredBars,
                        insufficientDetails
                    )
                );
            }

            state.lastTesterHistoryWarmUpProgress = overallProgress;
        }

        return progress.isReady;
    }

    /**
     * DB保存開始前に系列とストキャスハンドルを一度準備する。
     *
     * @param fromM5BarTime ウォームアップ中のM5足開始時刻。
     */
    void prepareTesterWarmUp(const datetime fromM5BarTime) {
        if (state.testerWarmUpPreparedAt > 0
                || state.calculator == NULL
                || state.oscillatorHandleManager == NULL) {
            return;
        }

        state.testerWarmUpAttemptCount++;

        bool isCalculated = state.calculator.calculateAt(
            state.oscillatorHandleManager,
            _Symbol,
            fromM5BarTime
        );
        bool isComplete = (
            state.calculator.validPairCount
                == state.calculator.getExpectedPairCount()
        );
        bool isPrepared = isCalculated && isComplete;

        if (!isPrepared) {
            if (state.testerWarmUpAttemptCount == 1
                    || state.testerWarmUpAttemptCount
                        % testerDiagnosticLogIntervalBars == 0) {
                state.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester warm-up is waiting. m5=%s attempt=%d reason=%s",
                        TimeToString(fromM5BarTime, TIME_DATE | TIME_MINUTES),
                        state.testerWarmUpAttemptCount,
                        getPreparationFailureReason()
                    )
                );
            }

            return;
        }

        state.testerWarmUpPreparedAt = fromM5BarTime;
        state.logger.info(
            __FUNCTION__,
            StringFormat(
                "tester warm-up resources initialized. m5=%s pairs=%d/%d reason=%s",
                TimeToString(fromM5BarTime, TIME_DATE | TIME_MINUTES),
                state.calculator.validPairCount,
                state.calculator.getExpectedPairCount(),
                getPreparationFailureReason()
            )
        );
    }

    /**
     * 再確認後も未準備だったM5スナップショットの再試行待ちを記録する。
     *
     * @param fromM5BarTime 再試行対象のM5足開始時刻。
     */
    void logTesterSnapshotRetryWait(const datetime fromM5BarTime) {
        state.testerRetryWaitCount++;
        string reason = getPreparationFailureReason();
        bool shouldLog = (
            state.testerRetryWaitCount == 1
                || state.testerRetryWaitCount
                    % testerDiagnosticLogIntervalBars == 0
        );
        state.lastRetryPreparationFailureReason = reason;

        if (!shouldLog) {
            return;
        }

        if (state.pendingH1M5BarTime == fromM5BarTime) {
            state.logger.info(__FUNCTION__, StringFormat(
                "tester snapshot waiting for H1 votes. m5=%s retryWaits=%d reason=%s",
                TimeToString(fromM5BarTime, TIME_DATE | TIME_MINUTES), state.testerRetryWaitCount, reason));

            return;
        }

        state.logger.error(
            __FUNCTION__,
            StringFormat(
                "tester snapshot waiting for next M5 retry. m5=%s retryWaits=%d pairs=%d/%d votes=%d reason=%s",
                TimeToString(fromM5BarTime, TIME_DATE | TIME_MINUTES),
                state.testerRetryWaitCount,
                state.calculator.validPairCount,
                state.calculator.getExpectedPairCount(),
                state.calculator.getPairVoteCount(),
                reason
            )
        );
    }

    /**
     * 直近集計の準備不足理由をログ用文字列として取得する。
     *
     * @return 準備不足理由。不明な場合はUNKNOWN。
     */
    string getPreparationFailureReason() {
        if (state.calculator == NULL) {
            return "calculator is NULL";
        }

        if (state.pendingH1M5BarTime > 0) {
            return StringFormat("closed H1 votes ready=%d/%d", state.readyH1PairCount,
                state.calculator.getExpectedPairCount());
        }

        string reason = state.calculator.getLastPreparationFailureReason();

        if (reason == "") {
            return "UNKNOWN";
        }

        return reason;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_TESTER_MQH
