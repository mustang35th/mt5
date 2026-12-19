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
#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllWindow.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TextHashUtil.mqh>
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
        this.window.bind(this.settings, this.symbolStates, this.logger);
        this.databaseContext = NULL;
        this.databaseReady = false;
        this.initialized = false;
        this.fatalError = false;
        this.settings.reset();
        this.window.reset();
        this.totalSavedCount = 0;
        this.fatalErrorText = "";
        ZeroMemory(this.databaseRun);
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
                || !this.initializeDatabase()) {
            this.destroy();

            return INIT_FAILED;
        }

        this.initialized = true;
        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "MTF_3in3 all-symbol alert is ready. runId=%I64d symbols=%d testerStart=%s evaluationStart=%s saveStart=%s expectedLast=%s warmUpH1=%d model=1_MINUTE_OHLC",
                this.databaseRun.id,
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
        if (!this.initialized || this.fatalError) {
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
        if (!this.initialized || this.fatalError) {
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

        if (!this.isBatchReady(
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
            this.setFatalError(
                __FUNCTION__,
                "pending snapshot remained before H1 evaluation"
            );

            return false;
        }

        if (this.window.evaluationStartedH1BarTime == 0) {
            this.window.evaluationStartedH1BarTime = fromH1BarTime;
            this.databaseRun.evaluationStartedAt = fromH1BarTime;
        }

        bool persistenceAllowed = this.settings.isPersistenceAllowed(
            fromH1BarTime
        );
        int total = this.symbolStates.Total();

        for (int i = 0; i < total; i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);
            ElliotAll *elliotAll = NULL;

            if (state != NULL) {
                elliotAll = this.findElliotAll(
                    fromElliotAllList,
                    state.symbolName
                );
            }

            if (!this.isSymbolStateReady(
                    state,
                    elliotAll,
                    fromH1BarTime,
                    decisionTime
                )) {
                string symbolName = "NULL";

                if (state != NULL) {
                    symbolName = state.symbolName;
                }

                this.setFatalError(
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
                    || !this.window.isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        decisionTime
                    )) {
                this.setFatalError(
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
                this.databaseRun.runUid,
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
                    || !this.window.isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        decisionTime
                    )) {
                state.pendingSnapshot.clear();
                this.setFatalError(
                    __FUNCTION__,
                    "failed to build synchronized H1 snapshot symbol="
                        + state.symbolName
                );

                return false;
            }

            state.pendingSnapshot.alert.runId = this.databaseRun.id;
            state.hasPendingSnapshot = true;
        }

        if (!this.savePendingSnapshots()) {
            this.setFatalError(
                __FUNCTION__,
                "all-symbol Alert snapshot save failed"
            );

            return false;
        }

        this.window.lastCompletedH1BarTime = fromH1BarTime;
        this.window.evaluatedH1Count++;
        this.databaseRun.lastCompletedH1BarTime = fromH1BarTime;
        this.databaseRun.evaluatedH1Count = this.window.evaluatedH1Count;
        this.databaseRun.savedAlertCount = this.totalSavedCount;
        bool collectionCompleted = fromH1BarTime
            == this.settings.testerExpectedLastH1BarTime;

        if (collectionCompleted) {
            this.databaseRun.status = "COMPLETED";
            this.databaseRun.completedAt = TimeLocal();
        } else {
            this.databaseRun.status = "RUNNING";
            this.databaseRun.completedAt = 0;
        }

        this.databaseRun.errorText = "";

        if (!this.persistRunProgress()) {
            this.setFatalError(
                __FUNCTION__,
                "failed to update common Alert Run progress"
            );

            return false;
        }

        if (this.window.evaluatedH1Count == 1
                || this.window.evaluatedH1Count % 100 == 0
                || fromH1BarTime == this.settings.testerSaveStartTime
                || collectionCompleted) {
            this.logger.info(
                __FUNCTION__,
                StringFormat(
                    "all-symbol H1 evaluation completed. runId=%I64d anchor=%s evaluated=%d saved=%d",
                    this.databaseRun.id,
                    this.window.formatDateTime(fromH1BarTime),
                    this.window.evaluatedH1Count,
                    this.totalSavedCount
                )
            );
        }

        return true;
    }

    /**
     * Returns true after an unrecoverable Run integrity failure.
     *
     * @return True when the common Run is invalid.
     */
    bool hasFatalError() const {
        return this.fatalError;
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
        return this.databaseRun.id;
    }

    /**
     * Finalizes the common Run and releases all owned resources.
     */
    void destroy() {
        this.finalizeRun();
        this.releaseDatabase();

        this.symbolStates.Clear();
        this.initialized = false;
        this.fatalError = false;
        this.settings.reset();
        this.window.reset();
        this.totalSavedCount = 0;
        this.fatalErrorText = "";
    }

private:
    /** H1基準足と全通貨の連続評価状態。 */
    Mtf3In3AlertAllWindow window;

    /** 全通貨テスターの期間・対象条件。 */
    Mtf3In3AlertAllSettings settings;

    /** Alert decision and database configuration. */
    ZigZagElliotConfig config;

    /** Per-symbol MTF_3in3 states. */
    CArrayObj symbolStates;

    /** Shared Alert database context. */
    ZigZagElliotAlertDatabaseContext *databaseContext;

    /** Shared Run for all 28 symbols. */
    ZigZagElliotAlertRunEntity databaseRun;

    /** Execution logger. */
    Logger logger;

    /** True while the database can persist records. */
    bool databaseReady;

    /** True after successful controller initialization. */
    bool initialized;

    /** True after an unrecoverable Run integrity failure. */
    bool fatalError;

    /** Number of Alert snapshots saved to the shared Run. */
    int totalSavedCount;

    /** First unrecoverable error recorded for the Run. */
    string fatalErrorText;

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
            this.setFatalError(this.window.errorMethod, this.window.errorText);
        }

        return fromResult;
    }

    /**
     * Checks that the List batch has one successful result per state.
     *
     * @param fromElliotAllList List analysis batch.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when all 28 results are usable at the common H1.
     */
    bool isBatchReady(
        ElliotAllList *fromElliotAllList,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromElliotAllList == NULL
                || fromElliotAllList.targetCount
                    != Mtf3In3AlertAllSettings::requiredTargetSymbolCount
                || fromElliotAllList.elliotAllList.Total()
                    != Mtf3In3AlertAllSettings::requiredTargetSymbolCount) {
            return false;
        }

        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);

            if (state == NULL) {
                return false;
            }

            ElliotAll *elliotAll = this.findElliotAll(
                fromElliotAllList,
                state.symbolName
            );

            if (elliotAll == NULL
                    || !elliotAll.isAnalysisSucceeded
                    || elliotAll.marketContext.timeFrame != PERIOD_H1
                    || !this.areAlertElliotsReady(elliotAll)
                    || elliotAll.tradeTimeInfo.serverTime
                        != fromDecisionTime
                    || !this.window.isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        fromDecisionTime
                    )) {
                return false;
            }
        }

        return true;
    }

    /**
     * Checks Elliott objects dereferenced by the H1 MTF_3in3 engine.
     *
     * @param fromElliotAll Reused List analysis.
     * @return True when MN1 through H1 and two current points are available.
     */
    bool areAlertElliotsReady(ElliotAll *fromElliotAll) {
        if (fromElliotAll == NULL
                || fromElliotAll.elliotCurrent == NULL
                || fromElliotAll.elliotCurrent.getLatestPoint2()
                    == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1,
            PERIOD_W1,
            PERIOD_D1,
            PERIOD_H4,
            PERIOD_H1
        };

        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);

            if (elliot == NULL
                    || elliot.getLatestWave() == NULL
                    || elliot.getLatestPoint() == NULL) {
                return false;
            }
        }

        return true;
    }

    /**
     * Checks per-symbol continuity immediately before EA evaluation.
     *
     * @param fromState Per-symbol state.
     * @param fromElliotAll Reused List analysis.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when the state can be advanced once.
     */
    bool isSymbolStateReady(
        Mtf3In3AlertSymbolState *fromState,
        ElliotAll *fromElliotAll,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromState == NULL
                || fromState.expertAdvisor == NULL
                || fromState.signalCount == NULL
                || fromElliotAll == NULL
                || fromState.hasPendingSnapshot
                || fromState.lastEvaluatedH1BarTime
                    == fromH1BarTime
                || fromState.lastEvaluatedH1BarTime
                    > fromH1BarTime) {
            return false;
        }

        if (this.window.lastCompletedH1BarTime == 0) {
            if (fromState.lastEvaluatedH1BarTime != 0) {
                return false;
            }
        } else if (fromState.lastEvaluatedH1BarTime
                != this.window.lastCompletedH1BarTime) {
            return false;
        }

        return fromElliotAll.tradeTimeInfo.serverTime
                == fromDecisionTime
            && this.window.isSymbolAnchorReady(
                fromState.symbolName,
                fromH1BarTime,
                fromDecisionTime
            );
    }

    /**
     * Finds one symbol result in the reused List batch.
     *
     * @param fromElliotAllList List analysis batch.
     * @param fromSymbolName Broker symbol name.
     * @return Matching result, or NULL.
     */
    ElliotAll *findElliotAll(
        ElliotAllList *fromElliotAllList,
        const string fromSymbolName
    ) {
        if (fromElliotAllList == NULL) {
            return NULL;
        }

        int total = fromElliotAllList.elliotAllList.Total();

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll =
                fromElliotAllList.elliotAllList.At(i);

            if (elliotAll != NULL
                    && elliotAll.marketContext.symbolName
                        == fromSymbolName) {
                return elliotAll;
            }
        }

        return NULL;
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
        if (!this.databaseReady || this.databaseContext == NULL) {
            return false;
        }

        ZigZagElliotAlertPersistenceService *persistenceService =
            this.databaseContext.getPersistenceService();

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
            this.totalSavedCount++;
        }

        return true;
    }

    /**
     * Opens the shared database and creates one RUNNING Run.
     *
     * @return True when the Run is ready for persistence.
     */
    bool initializeDatabase() {
        this.databaseContext = new ZigZagElliotAlertDatabaseContext(
            this.config.mtf3In3AlertDatabaseFileName,
            this.config.mtf3In3AlertDatabaseUseCommonFolder,
            false,
            true
        );

        if (this.databaseContext == NULL
                || !this.databaseContext.open()) {
            this.logger.error(
                __FUNCTION__,
                "all-symbol Alert database initialization failed"
            );
            this.releaseDatabase();

            return false;
        }

        this.setDatabaseRun();
        ZigZagElliotAlertPersistenceService *persistenceService =
            this.databaseContext.getPersistenceService();

        if (persistenceService == NULL
                || !persistenceService.saveRun(this.databaseRun)) {
            this.logger.error(
                __FUNCTION__,
                "all-symbol Alert database Run save failed"
            );
            this.releaseDatabase();

            return false;
        }

        this.databaseReady = true;

        return true;
    }

    /**
     * Builds metadata for the common 28-symbol Run.
     */
    void setDatabaseRun() {
        ZeroMemory(this.databaseRun);
        datetime localTime = TimeLocal();
        datetime marketTime = TimeCurrent();
        string inputText = this.createInputText();
        this.databaseRun.runUid = StringFormat(
            "%s_%I64u_%I64d",
            TimeUtil::formatYyyymmddhhmiss(localTime),
            GetTickCount64(),
            ChartID()
        );
        this.databaseRun.schemaVersion = 10;
        this.databaseRun.sourceMode = "TESTER";
        this.databaseRun.source = "ZIGZAG_ELLIOT";
        this.databaseRun.programName = MQLInfoString(MQL_PROGRAM_NAME);
        this.databaseRun.programVersion = "1.34";
        this.databaseRun.strategy = "MTF_3in3";
        this.databaseRun.strategyVersion = "MTF3IN3_V6";
        this.databaseRun.analysisVersion =
            ZigZagElliotAnalysisProfile::getAnalysisVersion();
        this.databaseRun.analysisInputText =
            ZigZagElliotAnalysisProfile::createCanonicalText();
        this.databaseRun.analysisInputHash =
            ZigZagElliotAnalysisProfile::createHash();
        this.databaseRun.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.databaseRun.sourceLogin =
            (long)AccountInfoInteger(ACCOUNT_LOGIN);
        this.databaseRun.sourceChartId = ChartID();
        this.databaseRun.terminalBuild =
            (int)TerminalInfoInteger(TERMINAL_BUILD);
        this.databaseRun.testerFrom = this.settings.testerStartTime;
        this.databaseRun.testerTo =
            this.settings.testerExpectedLastH1BarTime
                + PeriodSeconds(PERIOD_H1);
        this.databaseRun.testerModel = "1_MINUTE_OHLC";
        this.databaseRun.inputText = inputText;
        this.databaseRun.inputHash = this.createTextHash(inputText);
        this.databaseRun.startedAt = localTime;
        this.databaseRun.startedAtText =
            TimeUtil::formatYyyymmddhhmiss(localTime);
        this.databaseRun.marketStartedAt = marketTime;
        this.databaseRun.marketStartedAtText =
            TimeUtil::formatYyyymmddhhmiss(marketTime);
        this.databaseRun.createdAt = localTime;
        this.databaseRun.createdAtText =
            TimeUtil::formatYyyymmddhhmiss(localTime);
        this.databaseRun.status = "RUNNING";
        this.databaseRun.evaluationStartedAt = 0;
        this.databaseRun.lastCompletedH1BarTime = 0;
        this.databaseRun.evaluatedH1Count = 0;
        this.databaseRun.savedAlertCount = 0;
        this.databaseRun.completedAt = 0;
        this.databaseRun.errorText = "";
    }

    /**
     * Creates canonical execution settings for Run comparison.
     *
     * @return Alert settings, tester model, scope, and symbols.
     */
    string createInputText() {
        string inputText = "h1DisplayWaveEntryLimitEnabled="
            + (string)this.config.h1DisplayWaveEntryLimitEnabled;
        inputText += "|h1W1ConfirmationMode="
            + getH1W1ConfirmationModeText(
                this.config.h1W1ConfirmationMode
            );
        inputText += "|h1DirectionAlignmentMode="
            + getH1DirectionAlignmentModeText(
                this.config.h1DirectionAlignmentMode
            );
        inputText += "|h1Ema200ConfirmationMode="
            + getH1Ema200ConfirmationModeText(
                this.config.h1Ema200ConfirmationMode
            );
        inputText += "|currencyStrengthEnabled="
            + (string)this.config.currencyStrengthEnabled;
        inputText += "|currencyStrengthEntryFilterEnabled="
            + (string)this.config.currencyStrengthEntryFilterEnabled;
        inputText += "|currencyStrengthDatabaseProfile="
            + IntegerToString(
                (int)this.config.currencyStrengthDatabaseProfile
            );
        inputText += "|currencyStrengthVoteWeightMode="
            + IntegerToString(
                (int)this.config.currencyStrengthVoteWeightMode
            );
        inputText += "|executionScope=ALL_28";
        inputText += "|testerModel=1_MINUTE_OHLC";
        inputText += "|oneMinuteOhlcConfirmed="
            + (string)this.settings.oneMinuteOhlcConfirmed;
        inputText += "|testerStartTime="
            + StringFormat("%I64d", (long)this.settings.testerStartTime);
        inputText += "|testerEvaluationStartTime="
            + StringFormat(
                "%I64d",
                (long)this.settings.testerEvaluationStartTime
            );
        inputText += "|testerSaveStartTime="
            + StringFormat("%I64d", (long)this.settings.testerSaveStartTime);
        inputText += "|testerExpectedLastH1BarTime="
            + StringFormat(
                "%I64d",
                (long)this.settings.testerExpectedLastH1BarTime
            );
        inputText += "|testerMinimumWarmUpH1Bars="
            + IntegerToString(this.settings.testerMinimumWarmUpH1Bars);
        inputText += "|hostSymbol=" + this.settings.hostSymbolName;

        for (int i = 0; i < this.symbolStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = this.symbolStates.At(i);
            inputText += "|symbol" + IntegerToString(i) + "=";

            if (state != NULL) {
                inputText += state.symbolName;
            }
        }

        inputText += "|" + PriceMovementAnalyzer::getCalculationProfileText();

        return inputText;
    }

    /**
     * Updates mutable execution progress for the shared Run.
     *
     * @return True when the database row was updated.
     */
    bool persistRunProgress() {
        if (!this.databaseReady
                || this.databaseContext == NULL
                || this.databaseRun.id <= 0) {
            return false;
        }

        ZigZagElliotAlertPersistenceService *persistenceService =
            this.databaseContext.getPersistenceService();

        if (persistenceService == NULL) {
            return false;
        }

        return persistenceService.updateRunExecutionProgress(
            this.databaseRun
        );
    }

    /**
     * Marks the shared Run COMPLETED or FAILED before closing the DB.
     */
    void finalizeRun() {
        if (!this.databaseReady
                || this.databaseContext == NULL
                || this.databaseRun.id <= 0) {
            return;
        }

        if (!this.fatalError
                && this.databaseRun.status == "COMPLETED"
                && this.databaseRun.completedAt > 0
                && this.window.lastCompletedH1BarTime
                    == this.settings.testerExpectedLastH1BarTime
                && !this.hasPendingSnapshots()) {
            return;
        }

        if (!this.fatalError && this.hasPendingSnapshots()) {
            this.setFatalError(
                __FUNCTION__,
                "pending Alert snapshot remained at shutdown"
            );
        }

        if (!this.fatalError && this.window.evaluatedH1Count <= 0) {
            this.setFatalError(
                __FUNCTION__,
                "no all-symbol H1 evaluation completed"
            );
        }

        if (!this.fatalError
                && this.window.lastCompletedH1BarTime
                    != this.settings.testerExpectedLastH1BarTime) {
            this.setFatalError(
                __FUNCTION__,
                "expected final H1 was not reached expected="
                    + this.window.formatDateTime(
                        this.settings.testerExpectedLastH1BarTime
                    )
                    + " actual="
                    + this.window.formatDateTime(this.window.lastCompletedH1BarTime)
            );
        }

        if (!this.fatalError) {
            this.databaseRun.status = "COMPLETED";
            this.databaseRun.completedAt = TimeLocal();
            this.databaseRun.errorText = "";
        } else {
            this.databaseRun.status = "FAILED";

            if (this.databaseRun.completedAt <= 0) {
                this.databaseRun.completedAt = TimeLocal();
            }

            this.databaseRun.errorText = this.fatalErrorText;
        }

        this.databaseRun.evaluationStartedAt =
            this.window.evaluationStartedH1BarTime;
        this.databaseRun.lastCompletedH1BarTime =
            this.window.lastCompletedH1BarTime;
        this.databaseRun.evaluatedH1Count = this.window.evaluatedH1Count;
        this.databaseRun.savedAlertCount = this.totalSavedCount;

        bool isPersisted = this.persistRunProgress();
        string summary = StringFormat(
            "all-symbol Alert Run finalized. runId=%I64d status=%s evaluationStart=%s lastCompleted=%s expectedLast=%s evaluated=%d saved=%d pending=%d persisted=%d",
            this.databaseRun.id,
            this.databaseRun.status,
            this.window.formatDateTime(this.window.evaluationStartedH1BarTime),
            this.window.formatDateTime(this.window.lastCompletedH1BarTime),
            this.window.formatDateTime(this.settings.testerExpectedLastH1BarTime),
            this.window.evaluatedH1Count,
            this.totalSavedCount,
            this.countPendingSnapshots(),
            (int)isPersisted
        );

        if (this.fatalError || !isPersisted) {
            this.logger.error(__FUNCTION__, summary);
        } else {
            this.logger.info(__FUNCTION__, summary);
        }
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

    /**
     * Records the first unrecoverable Run integrity error.
     *
     * @param fromMethodName Calling method.
     * @param fromMessage Error detail.
     */
    void setFatalError(
        const string fromMethodName,
        const string fromMessage
    ) {
        if (this.fatalError) {
            return;
        }

        this.fatalError = true;
        this.fatalErrorText = fromMessage;
        this.logger.error(fromMethodName, fromMessage);

        if (this.databaseReady && this.databaseRun.id > 0) {
            this.databaseRun.status = "FAILED";
            this.databaseRun.evaluationStartedAt =
                this.window.evaluationStartedH1BarTime;
            this.databaseRun.lastCompletedH1BarTime =
                this.window.lastCompletedH1BarTime;
            this.databaseRun.evaluatedH1Count = this.window.evaluatedH1Count;
            this.databaseRun.savedAlertCount = this.totalSavedCount;
            this.databaseRun.completedAt = TimeLocal();
            this.databaseRun.errorText = this.fatalErrorText;

            if (!this.persistRunProgress()) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to persist FAILED Run status"
                );
            }
        }
    }

    /**
     * Creates an FNV-1a hash for execution settings.
     *
     * @param fromText Source text.
     * @return Unsigned 64-bit decimal text.
     */
    string createTextHash(const string fromText) {
        return TextHashUtil::createFnv1a64(fromText);
    }

    /**
     * Releases shared Alert database resources.
     */
    void releaseDatabase() {
        this.databaseReady = false;
        ZeroMemory(this.databaseRun);

        if (this.databaseContext != NULL) {
            this.databaseContext.close();
            delete this.databaseContext;
            this.databaseContext = NULL;
        }
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_ALL_CONTROLLER_MQH
