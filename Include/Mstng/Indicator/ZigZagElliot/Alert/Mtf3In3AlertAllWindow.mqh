//+------------------------------------------------------------------+
//|                                        Mtf3In3AlertAllWindow.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_ALL_WINDOW_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_ALL_WINDOW_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * Result of the pre-analysis all-symbol H1 anchor check.
 */
enum Mtf3In3AlertAllAnchorStatus {
    MTF3_IN3_ALERT_ALL_ANCHOR_FATAL = -1,
    MTF3_IN3_ALERT_ALL_ANCHOR_PENDING = 0,
    MTF3_IN3_ALERT_ALL_ANCHOR_READY = 1,
    MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED = 2,
    MTF3_IN3_ALERT_ALL_ANCHOR_SKIPPED = 3
};

/**
 * 全通貨のH1評価期間と初回時刻、連続性、同一足の再試行可否を管理する。
 */
class Mtf3In3AlertAllWindow {
public:
    /** H1 open observed at the first Strategy Tester server time. */
    datetime firstObservedH1BarTime;

    /** Last preflight H1 logged as skipped. */
    datetime lastSkippedH1BarTime;

    /** First H1 evaluated by all 28 per-symbol states. */
    datetime evaluationStartedH1BarTime;

    /** Last continuously completed H1 open. */
    datetime lastCompletedH1BarTime;

    /** Number of continuously evaluated H1 bars. */
    int evaluatedH1Count;

    /** 判定エラーの発生メソッド。 */
    string errorMethod;

    /** 判定エラーの詳細。 */
    string errorText;

    /**
     * Controllerが所有する設定・通貨一覧・ログを参照する。
     */
    void bind(Mtf3In3AlertAllSettings &fromSettings, CArrayObj &fromStates, Logger &fromLogger) {
        this.settings = GetPointer(fromSettings);
        this.symbolStates = GetPointer(fromStates);
        this.logger = GetPointer(fromLogger);
    }

    /**
     * Run開始前の状態に戻す。
     */
    void reset() {
        this.firstObservedH1BarTime = 0;
        this.lastSkippedH1BarTime = 0;
        this.evaluationStartedH1BarTime = 0;
        this.lastCompletedH1BarTime = 0;
        this.evaluatedH1Count = 0;
        this.errorMethod = "";
        this.errorText = "";
    }

    /**
     * Skips expensive all-symbol work before the configured evaluation range.
     *
     * @param fromH1BarTime Host H1 bar open time.
     * @return Skipped before evaluationStart, otherwise ready or fatal.
     */
    Mtf3In3AlertAllAnchorStatus prepareEvaluationWindow(
        const datetime fromH1BarTime
    ) {
        if (!this.validateFirstObservedH1BarTime(fromH1BarTime)) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (fromH1BarTime < this.settings.testerEvaluationStartTime) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_SKIPPED;
        }

        return MTF3_IN3_ALERT_ALL_ANCHOR_READY;
    }

    /**
     * Checks whether the current H1 can be analyzed without look-ahead.
     *
     * @param fromH1BarTime Host H1 bar open time.
     * @return Anchor status.
     */
    Mtf3In3AlertAllAnchorStatus prepareAnchor(
        const datetime fromH1BarTime
    ) {
        if (!this.validateFirstObservedH1BarTime(fromH1BarTime)) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (this.lastCompletedH1BarTime == fromH1BarTime) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED;
        }

        if (this.lastCompletedH1BarTime
                == this.settings.testerExpectedLastH1BarTime
                && fromH1BarTime
                    > this.settings.testerExpectedLastH1BarTime) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED;
        }

        if (fromH1BarTime <= 0) {
            this.recordError(__FUNCTION__, "H1 anchor is invalid");

            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (fromH1BarTime > this.settings.testerExpectedLastH1BarTime) {
            this.recordError(
                __FUNCTION__,
                "expected final H1 was not completed before anchor="
                    + this.formatDateTime(fromH1BarTime)
            );

            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (fromH1BarTime >= this.settings.testerSaveStartTime
                && this.evaluatedH1Count
                    < this.settings.testerMinimumWarmUpH1Bars) {
            this.recordError(
                __FUNCTION__,
                StringFormat(
                    "insufficient Alert state warm-up before saveStart anchor=%s actualH1=%d requiredH1=%d",
                    this.formatDateTime(fromH1BarTime),
                    this.evaluatedH1Count,
                    this.settings.testerMinimumWarmUpH1Bars
                )
            );

            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (this.evaluationStartedH1BarTime > 0
                && !this.isNextHostH1Bar(fromH1BarTime)) {
            this.recordError(
                __FUNCTION__,
                "H1 evaluation gap detected previous="
                    + this.formatDateTime(this.lastCompletedH1BarTime)
                    + " current=" + this.formatDateTime(fromH1BarTime)
            );

            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        datetime actualDecisionTime = TimeCurrent();

        if (!this.isDecisionWithinH1Anchor(
                actualDecisionTime,
                fromH1BarTime
            )) {
            return this.handleUnavailableAnchor(
                fromH1BarTime,
                "decision is outside H1 anchor actual="
                    + this.formatDateTime(actualDecisionTime),
                true,
                true
            );
        }

        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);

            if (state == NULL
                    || !this.isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        actualDecisionTime
                    )) {
                string symbolName = "NULL";

                if (state != NULL) {
                    symbolName = state.symbolName;
                }

                return this.handleUnavailableAnchor(
                    fromH1BarTime,
                    "all-symbol H1 anchor is unavailable symbol="
                        + symbolName,
                    true,
                    false
                );
            }
        }

        return MTF3_IN3_ALERT_ALL_ANCHOR_READY;
    }

    /**
     * Converts an unavailable H1 into same-H1 pending or fatal failure.
     *
     * @param fromH1BarTime Host H1 bar open time.
     * @param fromReason Failure reason.
     * @param fromAllowSameH1Retry True to retry while the anchor is current.
     * @param fromInfoLogEnabled True to log one INFO per pending H1.
     * @return Pending when retry or preflight skip is allowed, otherwise fatal.
     */
    Mtf3In3AlertAllAnchorStatus handleUnavailableAnchor(
        const datetime fromH1BarTime,
        const string fromReason,
        const bool fromAllowSameH1Retry,
        const bool fromInfoLogEnabled
    ) {
        if (!this.validateFirstObservedH1BarTime(fromH1BarTime)) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        datetime decisionTime = TimeCurrent();
        bool isCurrentH1 = this.isDecisionWithinH1Anchor(
            decisionTime,
            fromH1BarTime
        ) && iTime(this.settings.hostSymbolName, PERIOD_H1, 0)
            == fromH1BarTime;

        bool strictFailureRequired =
            this.evaluationStartedH1BarTime > 0
            || (this.settings.testerSaveStartTime > 0
                && fromH1BarTime >= this.settings.testerSaveStartTime);

        if (strictFailureRequired
                && (!fromAllowSameH1Retry || !isCurrentH1)) {
            this.recordError(
                __FUNCTION__,
                fromReason + " anchor="
                    + this.formatDateTime(fromH1BarTime)
            );

            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        if (fromInfoLogEnabled
                && this.lastSkippedH1BarTime != fromH1BarTime) {
            this.logger.info(
                __FUNCTION__,
                "all-symbol H1 pending. anchor="
                    + this.formatDateTime(fromH1BarTime)
                    + " reason=" + fromReason
            );
            this.lastSkippedH1BarTime = fromH1BarTime;
        } else if (!fromInfoLogEnabled) {
            this.logger.debug(
                __FUNCTION__,
                "all-symbol H1 synchronization pending. anchor="
                    + this.formatDateTime(fromH1BarTime)
                    + " reason=" + fromReason
            );
        }

        return MTF3_IN3_ALERT_ALL_ANCHOR_PENDING;
    }

    /**
     * Checks whether the decision time belongs to the anchored H1.
     *
     * @param fromDecisionTime Actual common decision time.
     * @param fromH1BarTime Expected H1 open.
     * @return True while the decision remains inside the anchored H1.
     */
    bool isDecisionWithinH1Anchor(
        const datetime fromDecisionTime,
        const datetime fromH1BarTime
    ) {
        int h1Seconds = PeriodSeconds(PERIOD_H1);

        if (fromDecisionTime < fromH1BarTime
                || fromH1BarTime <= 0
                || h1Seconds <= 0) {
            return false;
        }

        return fromDecisionTime < fromH1BarTime + h1Seconds;
    }

    /**
     * Checks one symbol for the anchored H1 and a current-H1 tick.
     *
     * @param fromSymbolName Broker symbol name.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when the symbol has reached the common H1 without a future tick.
     */
    bool isSymbolAnchorReady(
        const string fromSymbolName,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromSymbolName == ""
                || iTime(fromSymbolName, PERIOD_H1, 0)
                    != fromH1BarTime) {
            return false;
        }

        MqlTick tick;
        ZeroMemory(tick);

        if (!SymbolInfoTick(fromSymbolName, tick)) {
            return false;
        }

        return tick.time >= fromH1BarTime
            && tick.time <= fromDecisionTime;
    }

    /**
     * Formats a datetime for logs.
     *
     * @param fromTime Datetime value.
     * @return NONE for zero, otherwise date and seconds.
     */
    string formatDateTime(const datetime fromTime) {
        if (fromTime <= 0) {
            return "NONE";
        }

        return TimeToString(
            fromTime,
            TIME_DATE | TIME_MINUTES | TIME_SECONDS
        );
    }

private:
    /** 収集条件。非所有。 */
    Mtf3In3AlertAllSettings *settings;

    /** 通貨別の判定状態。非所有。 */
    CArrayObj *symbolStates;

    /** 診断用ロガー。非所有。 */
    Logger *logger;

    /**
     * 期間判定の失敗理由を呼び出し側へ渡す。
     */
    void recordError(const string fromMethod, const string fromMessage) {
        this.errorMethod = fromMethod;
        this.errorText = fromMessage;
    }

    /**
     * Verifies that the declared tester start is the first server time.
     *
     * @param fromH1BarTime H1 open observed for diagnostics.
     * @return True when the first observed server time matches testerStartTime.
     */
    bool validateFirstObservedH1BarTime(
        const datetime fromH1BarTime
    ) {
        if (this.firstObservedH1BarTime == 0) {
            this.firstObservedH1BarTime = fromH1BarTime;
            datetime firstObservedServerTime = TimeCurrent();

            if (firstObservedServerTime != this.settings.testerStartTime) {
                this.recordError(
                    __FUNCTION__,
                    "tester start does not match first observation expected="
                        + this.formatDateTime(this.settings.testerStartTime)
                        + " actualH1="
                        + this.formatDateTime(
                            this.firstObservedH1BarTime
                        )
                        + " actualServer="
                        + this.formatDateTime(
                            firstObservedServerTime
                        )
                );

                return false;
            }
        }

        return true;
    }

    /**
     * Checks continuity against actual host H1 bars, including weekends.
     *
     * @param fromH1BarTime Candidate current H1 open.
     * @return True when the previous completed H1 is shift 1.
     */
    bool isNextHostH1Bar(const datetime fromH1BarTime) {
        if (this.lastCompletedH1BarTime <= 0
                || fromH1BarTime <= this.lastCompletedH1BarTime
                || iTime(this.settings.hostSymbolName, PERIOD_H1, 0)
                    != fromH1BarTime) {
            return false;
        }

        int previousShift = iBarShift(
            this.settings.hostSymbolName,
            PERIOD_H1,
            this.lastCompletedH1BarTime,
            true
        );

        return previousShift == 1;
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_ALL_WINDOW_MQH
