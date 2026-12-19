//+------------------------------------------------------------------+
//|                                    Mtf3In3AlertAllController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_ALL_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_ALL_CONTROLLER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllWindow.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertAllRun.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * Evaluates 28 symbols with per-symbol state and one shared Alert DB Run.
 *
 * ElliotAll objects are reused from ZigZagElliotList. Only the MTF_3in3 EA
 * and SignalCount are retained separately for each symbol. The H1 bar open is
 * retained as the common anchor, while evaluation waits within that H1 until
 * every symbol has reached the same bar.
 */
class Mtf3In3AlertAllController {
public:
    /**
     * Initializes owned pointers and execution state.
     */
    Mtf3In3AlertAllController() {
        this.run.bind(this.config, this.settings, this.window, this.symbolStates, this.logger);
        this.window.bind(this.settings, this.symbolStates, this.logger);
        this.initialized = false;
        this.settings.reset();
        this.window.reset();
    }

    /**
     * Releases owned resources.
     */
    ~Mtf3In3AlertAllController() {
        this.destroy();
    }

    /**
     * Initializes all per-symbol states and creates one shared DB Run.
     *
     * @param fromMarketContext Host List market context.
     * @param fromConfig Alert and database configuration.
     * @param fromSymbolNameInfoAll Resolved 28-symbol list.
     * @param fromTesterStartTime Configured tester start time.
     * @param fromTesterEvaluationStartTime First H1 open eligible for evaluation.
     * @param fromTesterSaveStartTime First H1 open eligible for saving.
     * @param fromTesterExpectedLastH1BarTime Required final H1 open.
     * @param fromTesterMinimumWarmUpH1Bars Required pre-save evaluations.
     * @param fromOneMinuteOhlcConfirmed True when tester model is 1 minute OHLC.
     * @return MQL initialization result.
     */
    int initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig,
        SymbolNameInfoAll &fromSymbolNameInfoAll,
        const datetime fromTesterStartTime,
        const datetime fromTesterEvaluationStartTime,
        const datetime fromTesterSaveStartTime,
        const datetime fromTesterExpectedLastH1BarTime,
        const int fromTesterMinimumWarmUpH1Bars,
        const bool fromOneMinuteOhlcConfirmed
    ) {
        this.destroy();

        this.config = fromConfig;
        this.config.applyH1EntryPolicy();
        this.settings.testerMode = Util::isStrategyTester();
        this.settings.oneMinuteOhlcConfirmed = fromOneMinuteOhlcConfirmed;
        this.settings.hostSymbolName = fromMarketContext.symbolName;
        this.settings.testerStartTime = fromTesterStartTime;
        this.settings.testerEvaluationStartTime =
            fromTesterEvaluationStartTime;

        if (this.settings.testerEvaluationStartTime <= 0) {
            this.settings.testerEvaluationStartTime = this.settings.testerStartTime;
        }

        this.settings.testerSaveStartTime = fromTesterSaveStartTime;
        this.settings.testerExpectedLastH1BarTime =
            fromTesterExpectedLastH1BarTime;
        this.settings.testerMinimumWarmUpH1Bars =
            fromTesterMinimumWarmUpH1Bars;
        MarketContext allContext(
            "ALL",
            PERIOD_H1,
            TimeUtil::convertTimeFrameToString(PERIOD_H1),
            0
        );
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(allContext);

        if (!this.settings.validateInputs(
                fromMarketContext,
                fromSymbolNameInfoAll, this.config, this.logger
            )) {
            this.destroy();

            return INIT_PARAMETERS_INCORRECT;
        }

        int total = fromSymbolNameInfoAll.size();

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info =
                fromSymbolNameInfoAll.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                this.logger.error(
                    __FUNCTION__,
                    "target symbol state is invalid"
                );
                this.destroy();

                return INIT_FAILED;
            }

            Mtf3In3AlertSymbolState *state =
                new Mtf3In3AlertSymbolState();

            if (state == NULL
                    || !state.initialize(info.symbolName, this.config)
                    || !this.symbolStates.Add(state)) {
                if (state != NULL) {
                    delete state;
                }

                this.logger.error(
                    __FUNCTION__,
                    "failed to create symbol alert state symbol="
                        + info.symbolName
                );
                this.destroy();

                return INIT_FAILED;
            }
        }

        if (this.symbolStates.Total() != Mtf3In3AlertAllSettings::requiredTargetSymbolCount
                || !this.run.initializeDatabase()) {
            this.destroy();

            return INIT_FAILED;
        }

        this.initialized = true;
        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "MTF_3in3 all-symbol alert is ready. runId=%I64d symbols=%d testerStart=%s evaluationStart=%s saveStart=%s expectedLast=%s warmUpH1=%d model=1_MINUTE_OHLC",
                this.run.databaseRun.id,
                this.symbolStates.Total(),
                this.window.formatDateTime(this.settings.testerStartTime),
                this.window.formatDateTime(this.settings.testerEvaluationStartTime),
                this.window.formatDateTime(this.settings.testerSaveStartTime),
                this.window.formatDateTime(this.settings.testerExpectedLastH1BarTime),
                this.settings.testerMinimumWarmUpH1Bars
            )
        );

        return INIT_SUCCEEDED;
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
        if (!this.initialized || this.run.fatalError) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        return this.checkWindowResult(this.window.prepareEvaluationWindow(fromH1BarTime));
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
        if (!this.initialized || this.run.fatalError) {
            return MTF3_IN3_ALERT_ALL_ANCHOR_FATAL;
        }

        return this.checkWindowResult(this.window.prepareAnchor(fromH1BarTime));
    }

    /**
     * Records an incomplete List batch for the current H1.
     *
     * @param fromH1BarTime Host H1 bar open time.
     * @param fromReason Failure reason.
     * @return Resulting anchor status.
     */
    Mtf3In3AlertAllAnchorStatus handleUnavailableAnalysis(
        const datetime fromH1BarTime,
        const string fromReason
    ) {
        return this.handleUnavailableAnchor(
            fromH1BarTime,
            fromReason,
            false,
            false
        );
    }

    /**
     * Records a retryable incomplete List batch for the current H1.
     *
     * @param fromH1BarTime Host H1 bar open time.
     * @param fromReason Pending reason.
     * @return Resulting anchor status.
     */
    Mtf3In3AlertAllAnchorStatus handlePendingAnalysis(
        const datetime fromH1BarTime,
        const string fromReason
    ) {
        return this.handleUnavailableAnchor(
            fromH1BarTime,
            fromReason,
            true,
            true
        );
    }

    /**
     * Reuses the List batch and evaluates all per-symbol Alert states.
     *
     * @param fromElliotAllList Complete 28-symbol List analysis.
     * @param fromH1BarTime Host H1 bar open time.
     * @return True when evaluation, saving, and Run update succeeded.
     */
    bool execute(
        ElliotAllList *fromElliotAllList,
        const datetime fromH1BarTime
    ) {
        Mtf3In3AlertAllAnchorStatus anchorStatus =
            this.prepareAnchor(fromH1BarTime);

        if (anchorStatus == MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED) {
            return true;
        }

        if (anchorStatus != MTF3_IN3_ALERT_ALL_ANCHOR_READY) {
            return false;
        }

        datetime decisionTime = TimeCurrent();

        if (!this.window.isDecisionWithinH1Anchor(
                decisionTime,
                fromH1BarTime
            )) {
            this.handleUnavailableAnchor(
                fromH1BarTime,
                "decision changed outside H1 anchor actual="
                    + this.window.formatDateTime(decisionTime),
                true,
                true
            );

            return false;
        }

        if (!Mtf3In3AlertReadiness::isBatchReady(
                this.symbolStates,
                fromElliotAllList,
                fromH1BarTime,
                decisionTime
            )) {
            this.handleUnavailableAnchor(
                fromH1BarTime,
                "List analysis batch is incomplete",
                true,
                true
            );

            return false;
        }

        if (this.hasPendingSnapshots()) {
            this.run.setFatalError(
                __FUNCTION__,
                "pending snapshot remained before H1 evaluation"
            );

            return false;
        }

        if (this.window.evaluationStartedH1BarTime == 0) {
            this.window.evaluationStartedH1BarTime = fromH1BarTime;
            this.run.databaseRun.evaluationStartedAt = fromH1BarTime;
        }

        bool persistenceAllowed = this.settings.isPersistenceAllowed(
            fromH1BarTime
        );
        int total = this.symbolStates.Total();

        for (int i = 0; i < total; i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);
            ElliotAll *elliotAll = NULL;

            if (state != NULL) {
                elliotAll = Mtf3In3AlertReadiness::findElliotAll(
                    fromElliotAllList,
                    state.symbolName
                );
            }

            if (!Mtf3In3AlertReadiness::isSymbolStateReady(
                    this.window.lastCompletedH1BarTime,
                    state,
                    elliotAll,
                    fromH1BarTime,
                    decisionTime
                )) {
                string symbolName = "NULL";

                if (state != NULL) {
                    symbolName = state.symbolName;
                }

                this.run.setFatalError(
                    __FUNCTION__,
                    "invalid symbol state before alert analysis symbol="
                        + symbolName
                );

                return false;
            }

            elliotAll.isH1DisplayWaveEntryLimitEnabled =
                this.config.h1DisplayWaveEntryLimitEnabled;
            elliotAll.isCurrencyStrengthEntryFilterEnabled = false;

            state.expertAdvisor.analyze(
                elliotAll,
                state.signalCount
            );

            if (TimeCurrent() != decisionTime
                    || elliotAll.tradeTimeInfo.serverTime
                        != decisionTime
                    || !Mtf3In3AlertReadiness::isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        decisionTime
                    )) {
                this.run.setFatalError(
                    __FUNCTION__,
                    "H1 boundary changed during alert analysis symbol="
                        + state.symbolName
                );

                return false;
            }

            state.lastEvaluatedH1BarTime = fromH1BarTime;

            if (!state.expertAdvisor.isAlert
                    || !persistenceAllowed) {
                continue;
            }

            Mtf3In3AlertResult alertResult =
                state.expertAdvisor.getAlertResult();
            state.pendingSnapshot.clear();
            bool isBuilt = Mtf3In3AlertSnapshotBuilder::build(
                elliotAll,
                alertResult,
                this.run.databaseRun.runUid,
                "ZIGZAG_ELLIOT",
                0,
                state.expertAdvisor.alertText,
                state.pendingSnapshot,
                state.expertAdvisor.getJudgmentElliotAll(),
                state.expertAdvisor.getCorrectionTimeFrame(),
                state.expertAdvisor.getJudgmentAlertText()
            );

            if (!isBuilt
                    || state.pendingSnapshot.alert.serverTime
                        != decisionTime
                    || state.pendingSnapshot.alert.currentBarTime
                        != fromH1BarTime
                    || !Mtf3In3AlertReadiness::isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        decisionTime
                    )) {
                state.pendingSnapshot.clear();
                this.run.setFatalError(
                    __FUNCTION__,
                    "failed to build synchronized H1 snapshot symbol="
                        + state.symbolName
                );

                return false;
            }

            state.pendingSnapshot.alert.runId = this.run.databaseRun.id;
            state.hasPendingSnapshot = true;
        }

        if (!this.savePendingSnapshots()) {
            this.run.setFatalError(
                __FUNCTION__,
                "all-symbol Alert snapshot save failed"
            );

            return false;
        }

        return this.run.completeEvaluation(fromH1BarTime);
    }

    /**
     * Returns true after an unrecoverable Run integrity failure.
     *
     * @return True when the common Run is invalid.
     */
    bool hasFatalError() const {
        return this.run.fatalError;
    }

    /**
     * Returns true after the configured final H1 completed.
     *
     * @return True when the collection range is complete.
     */
    bool isCollectionCompleted() const {
        return this.window.lastCompletedH1BarTime > 0
            && this.window.lastCompletedH1BarTime
                == this.settings.testerExpectedLastH1BarTime;
    }

    /**
     * Returns the shared Alert Run ID.
     *
     * @return Run ID, or zero before database initialization.
     */
    long getRunId() const {
        return this.run.databaseRun.id;
    }

    /**
     * Finalizes the common Run and releases all owned resources.
     */
    void destroy() {
        this.run.finalizeRun(this.countPendingSnapshots());
        this.run.releaseDatabase();

        this.symbolStates.Clear();
        this.initialized = false;
        this.settings.reset();
        this.window.reset();
    }

private:
    /** 全通貨で共有するDB接続と評価Run。 */
    Mtf3In3AlertAllRun run;

    /** H1基準足と全通貨の連続評価状態。 */
    Mtf3In3AlertAllWindow window;

    /** 全通貨テスターの期間・対象条件。 */
    Mtf3In3AlertAllSettings settings;

    /** Alert decision and database configuration. */
    ZigZagElliotConfig config;

    /** Per-symbol MTF_3in3 states. */
    CArrayObj symbolStates;

    /** Execution logger. */
    Logger logger;

    /** True after successful controller initialization. */
    bool initialized;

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
        return this.checkWindowResult(this.window.handleUnavailableAnchor(
            fromH1BarTime, fromReason, fromAllowSameH1Retry, fromInfoLogEnabled
        ));
    }

    /**
     * 期間判定が検出した最初のエラーを、既存のRun停止処理へ渡す。
     */
    Mtf3In3AlertAllAnchorStatus checkWindowResult(const Mtf3In3AlertAllAnchorStatus fromResult) {
        if (fromResult == MTF3_IN3_ALERT_ALL_ANCHOR_FATAL) {
            this.run.setFatalError(this.window.errorMethod, this.window.errorText);
        }

        return fromResult;
    }

    /**
     * Returns true when at least one staged snapshot exists.
     *
     * @return True when a staged snapshot exists.
     */
    bool hasPendingSnapshots() {
        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);

            if (state != NULL && state.hasPendingSnapshot) {
                return true;
            }
        }

        return false;
    }

    /**
     * Saves all staged Alerts under the same Run ID.
     *
     * @return True when every staged snapshot was saved.
     */
    bool savePendingSnapshots() {
        if (!this.run.databaseReady || this.run.databaseContext == NULL) {
            return false;
        }

        ZigZagElliotAlertPersistenceService *persistenceService =
            this.run.databaseContext.getPersistenceService();

        if (persistenceService == NULL) {
            return false;
        }

        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);

            if (state == NULL || !state.hasPendingSnapshot) {
                continue;
            }

            if (!persistenceService.saveSnapshot(
                    state.pendingSnapshot.alert,
                    state.pendingSnapshot.timeFrames,
                    state.pendingSnapshot.points,
                    state.pendingSnapshot.correction,
                    state.pendingSnapshot.correctedTimeFrames,
                    state.pendingSnapshot.correctedPoints
                )) {
                this.logger.error(
                    __FUNCTION__,
                    "all-symbol Alert database save failed symbol="
                        + state.symbolName
                );

                return false;
            }

            state.lastSavedH1BarTime =
                state.pendingSnapshot.alert.currentBarTime;
            state.clearPendingSnapshot();
            this.run.totalSavedCount++;
        }

        return true;
    }

    /**
     * Counts staged snapshots that were not saved.
     *
     * @return Number of pending snapshots.
     */
    int countPendingSnapshots() {
        int pendingCount = 0;

        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);

            if (state != NULL && state.hasPendingSnapshot) {
                pendingCount++;
            }
        }

        return pendingCount;
    }

};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_ALL_CONTROLLER_MQH
