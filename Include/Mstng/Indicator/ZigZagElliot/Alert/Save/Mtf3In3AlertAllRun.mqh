//+------------------------------------------------------------------+
//|                                           Mtf3In3AlertAllRun.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_ALL_RUN_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_ALL_RUN_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllWindow.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TextHashUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 全通貨共通のRunとDB接続を所有し、進捗・完了・失敗を記録する。
 */
class Mtf3In3AlertAllRun {
public:
    /** Shared Run for all 28 symbols. */
    ZigZagElliotAlertRunEntity databaseRun;

    /** Shared Alert database context. */
    ZigZagElliotAlertDatabaseContext *databaseContext;

    /** True while the database can persist records. */
    bool databaseReady;

    /** True after an unrecoverable Run integrity failure. */
    bool fatalError;

    /** Number of Alert snapshots saved to the shared Run. */
    int totalSavedCount;

    /**
     * DB未接続のRunを作成する。
     */
    Mtf3In3AlertAllRun() {
        this.databaseContext = NULL;
        this.releaseDatabase();
    }

    /**
     * Controllerが所有する設定、連続評価状態、通貨一覧、ロガーを参照する。
     */
    void bind(
        ZigZagElliotConfig &fromConfig,
        Mtf3In3AlertAllSettings &fromSettings,
        Mtf3In3AlertAllWindow &fromWindow,
        CArrayObj &fromStates,
        Logger &fromLogger
    ) {
        this.config = GetPointer(fromConfig);
        this.settings = GetPointer(fromSettings);
        this.window = GetPointer(fromWindow);
        this.symbolStates = GetPointer(fromStates);
        this.logger = GetPointer(fromLogger);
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
     * 全通貨の保存成功後に評価件数を進め、Runの進捗を永続化する。
     */
    bool completeEvaluation(const datetime fromH1BarTime) {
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
     * Marks the shared Run COMPLETED or FAILED before closing the DB.
     */
    void finalizeRun(const int fromPendingCount) {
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
                && fromPendingCount == 0) {
            return;
        }

        if (!this.fatalError && fromPendingCount > 0) {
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
            fromPendingCount,
            (int)isPersisted
        );

        if (this.fatalError || !isPersisted) {
            this.logger.error(__FUNCTION__, summary);
        } else {
            this.logger.info(__FUNCTION__, summary);
        }
    }

    /**
     * Releases shared Alert database resources.
     */
    void releaseDatabase() {
        this.databaseReady = false;
        this.fatalError = false;
        this.totalSavedCount = 0;
        this.fatalErrorText = "";
        ZeroMemory(this.databaseRun);

        if (this.databaseContext != NULL) {
            this.databaseContext.close();
            delete this.databaseContext;
            this.databaseContext = NULL;
        }
    }

private:
    /** First unrecoverable error recorded for the Run. */
    string fatalErrorText;

    /** 判定と保存の設定。非所有。 */
    ZigZagElliotConfig *config;

    /** 検証期間。非所有。 */
    Mtf3In3AlertAllSettings *settings;

    /** 連続評価の進捗。非所有。 */
    Mtf3In3AlertAllWindow *window;

    /** 入力設定文字列に含める通貨一覧。非所有。 */
    CArrayObj *symbolStates;

    /** ログ出力先。非所有。 */
    Logger *logger;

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
     * Creates an FNV-1a hash for execution settings.
     *
     * @param fromText Source text.
     * @return Unsigned 64-bit decimal text.
     */
    string createTextHash(const string fromText) {
        return TextHashUtil::createFnv1a64(fromText);
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_ALL_RUN_MQH
