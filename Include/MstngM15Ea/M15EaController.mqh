//+------------------------------------------------------------------+
//|                                              M15EaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_CONTROLLER_MQH
#define MSTNGM15EA_CONTROLLER_MQH

#include <MstngEaCommon\Runtime\EaClock.mqh>
#include <MstngEaCommon\Runtime\EaDecisionAudit.mqh>
#include <MstngEaCommon\Runtime\EaDecisionMapper.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngEaCommon\Runtime\EaEntrySafety.mqh>
#include <MstngEaCommon\Runtime\EaEntrySubmission.mqh>
#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaPersistenceLifecycle.mqh>
#include <MstngEaCommon\Runtime\EaRunMapper.mqh>
#include <MstngEaCommon\Runtime\EaTrailController.mqh>
#include <MstngM15Ea\Config\M15EaConfig.mqh>
#include <MstngM15Ea\Persistence\M15EaPersistenceService.mqh>
#include <MstngM15Ea\Runtime\M15EaDecisionBuilder.mqh>
#include <MstngM15Ea\Runtime\M15EaInstanceLock.mqh>
#include <MstngM15Ea\Runtime\M15EaOperationLogger.mqh>
#include <MstngM15Ea\Strategy\M15EaStrategy.mqh>
#include <MstngM15Ea\Trade\M15EaTradePolicy.mqh>

/**
 * M15の判定と専用DBを、共通の回数管理・発注・復元へ接続する。
 * 判定の確定と保存を発注より先に行い、保護処理はEntryと独立して実行する。
 */
class M15EaController : public EaPersistenceLifecycle<M15EaConfig, M15EaOperationLogger, M15EaInstanceLock,
        M15EaPersistenceService, M15EaRunEntity, M15EaDecisionEntity, M15EaTradePolicy> {
public:
    /**
     * 発注権限のない未初期化状態を作る。
     */
    M15EaController() {
        this.initializationAttempted = false;
        this.started = false;
        this.initializePersistenceState(PERIOD_M15);
        this.nextEntryTick = 0;
        this.lastWarmupBar = 0;
    }

    /**
     * 設定・排他・保存状態を準備する。初期化中に注文は送らない。
     */
    bool initialize(const string fromSymbol, const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime = 0,
            const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        if (this.initializationAttempted) {
            return false;
        }

        this.initializationAttempted = true;
        if (!this.config.initialize(fromSymbol, fromLotSize, fromMaxInitialStopLossPips,
                fromTesterTradeStartTime, fromDirectionCorrectionEnabled,
                fromH4MaxFibonacciExpansionPercent, fromH1MaxFibonacciExpansionPercent)) {
            this.logger.error("M15EaController.initialize", this.config.lastError);
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);

        if (!this.strategy.initialize(this.config.symbolName, this.config.directionCorrectionEnabled,
                this.config.h4MaxFibonacciExpansionPercent, this.config.h1MaxFibonacciExpansionPercent)) {
            this.logger.error("M15EaController.initialize", this.strategy.getLastError());
            return false;
        }

        if (!this.instanceLock.acquire(this.config.lockScope)) {
            this.logger.error("M15EaController.initialize", "INSTANCE_ALREADY_LOCKED");
            this.strategy.destroy();
            return false;
        }

        this.recoveryStartedAt = TimeLocal();

        EaRunMapper::initialize(this.run, this.config,
            M15EaConfig::getProgramVersion(), M15EaConfig::getStrategyVersion());
        if (StringLen(this.run.configHash) != 64 || StringLen(this.run.analysisInputHash) != 64) {
            this.logger.error("M15EaController.initialize", "CONFIG_HASH_UNAVAILABLE");
            this.strategy.destroy();
            this.instanceLock.release();
            return false;
        }

        this.started = true;
        this.trailController.initialize(this.config.symbolName, PERIOD_M15);
        this.nextEntryTick = GetTickCount64() + 1000;

        if (!this.connectAndRestore()) {
            this.logger.error("M15EaController.initialize", "DB制限状態: " + this.persistence.getLastError());
        }
        if (this.leaseLost) {
            return false;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + 5000;
        this.logger.info("M15EaController.initialize", "START " + this.config.contextKey
            + " DB=" + this.config.databaseFileName + " " + this.config.createCanonicalText());

        return true;
    }

    /**
     * Lease保守とLIVE評価用に1秒Timerを一度設定する。
     */
    bool startTimer() {
        if (!this.started) {
            return false;
        }

        if (!this.eventTimer.startNormal()) {
            this.logger.error("M15EaController.startTimer", "TIMER_START_FAILED");

            return false;
        }

        return true;
    }

    /**
     * SL保護を先に実行し、Testerだけ新規判定を行う。
     */
    void onTick() {
        if (!this.started) {
            return;
        }

        this.maintainPersistence();

        datetime barTime = iTime(this.config.symbolName, PERIOD_M15, 0);
        if (this.executorInitialized) {
            this.updateManagementAuthority();
            this.executor.reconcile();
            this.executor.processPending(barTime);
            this.trailController.processTrail(barTime, this.strategy, this.executor);
        }

        if (this.config.isTester) {
            this.evaluateEntry();
        }
    }

    /**
     * Leaseと保存を保守し、LIVEは初回1秒・以降30秒で判定する。
     */
    void onTimer() {
        if (!this.started) {
            return;
        }

        this.maintainPersistence();

        if (this.executorInitialized) {
            this.updateManagementAuthority();
            this.executor.reconcile();
        }

        if (!this.config.isTester && GetTickCount64() >= this.nextEntryTick) {
            this.nextEntryTick = GetTickCount64() + 30000;
            this.evaluateEntry();
        }
    }

    /**
     * 約定・注文・SL通知を共通実行部へ渡す。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (this.started && this.executorInitialized) {
            this.executor.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 最後の保存・無発注照合を行い、建玉とbroker SLを残して終了する。
     */
    void shutdown(const int fromReason) {
        this.eventTimer.reset();

        if (this.started) {
            this.finishPersistence(fromReason);
            this.logger.info("M15EaController.shutdown", "STOP reason=" + IntegerToString(fromReason));
        }

        this.started = false;
        this.closePersistence();
        this.strategy.destroy();
        this.instanceLock.release();
    }

private:
    /** 再初期化による保存先の取り違えを防ぐ。 */
    bool initializationAttempted;

    /** 設定と排他取得が完了した場合true。 */
    bool started;

    /** Timer設定成功状態。 */
    EaEventTimer eventTimer;

    /** LIVEの次回Entry評価時刻。 */
    ulong nextEntryTick;

    /** M15の新規バーごとのトレイル制御。 */
    EaTrailController<M15EaStrategySnapshot> trailController;

    /** 売買開始前に履歴を確認したM15バー。 */
    datetime lastWarmupBar;

    /** M15の分析・既存戦略判定。 */
    M15EaStrategy strategy;

    /**
     * 分析成功バーの初回だけJudgeを確定し、原子的保存成功後に送信する。
     */
    void evaluateEntry() {
        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            this.processTesterWarmup();
            return;
        }

        if (!this.eventTimer.isNormalReady() || !this.entryController.isRestored()
                || !this.executorInitialized || this.run.id <= 0) {
            return;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_M15, 0);
        if (barTime <= 0) {
            return;
        }

        datetime expiredBar = this.entryController.observe(barTime);
        if (expiredBar > 0) {
            M15EaDecisionEntity unavailable;
            EaDecisionMapper::initialize(unavailable, expiredBar, this.run.id, this.config);
            unavailable.reasonCode = "ANALYSIS_UNAVAILABLE";
            this.enqueueDecision(unavailable, "");
            this.flushDecisions();
        }

        M15EaStrategySnapshot snapshot;
        bool waiting = false;
        if (!this.entryController.evaluate(barTime, this.config.isTester, this.strategy,
                this.executor, snapshot, waiting)) {
            if (waiting) {
                this.logAnalysisWait(barTime);
            }

            return;
        }

        M15EaDecisionEntity decision;
        EaDecisionMapper::build(decision, snapshot, this.run.id, this.config, PERIOD_M15);
        this.entryController.finalize(barTime, decision, this.auditStateLost);

        if (decision.isStrategyEntry) {
            bool storageReady = !this.leaseLost && this.databaseReady && ArraySize(this.decisionQueue) == 0;
            EaEntrySafety::apply(this.config, this.executor, snapshot, decision,
                this.auditStateLost, storageReady, 10.0);
        }

        if (!M15EaDecisionBuilder::seal(decision, this.config.digits, snapshot.analysisSnapshotText)) {
            this.auditStateLost = true;
            decision.reasonCode = "SNAPSHOT_HASH_UNAVAILABLE";
            this.enqueueDecision(decision, snapshot.analysisSnapshotText);
            return;
        }

        if (decision.decision != "SKIP") {
            if (EaEntrySubmission::saveAndSend(this.run.id, decision, this.persistence, this.executor)) {
                this.logDecision(decision);
                return;
            }

            decision.reasonCode = "DB_UNAVAILABLE";
            this.databaseReady = false;
        }

        this.enqueueDecision(decision, snapshot.analysisSnapshotText);
        this.flushDecisions();
    }

    /**
     * Tester開始前はM15バーごとの履歴準備だけを行う。
     */
    void processTesterWarmup() {
        datetime barTime = iTime(this.config.symbolName, PERIOD_M15, 0);
        if (barTime <= 0 || barTime == this.lastWarmupBar) {
            return;
        }

        this.lastWarmupBar = barTime;
        if (!this.strategy.prepareHistory(this.config.testerTradeStartTime)) {
            this.logAnalysisWait(barTime);
        }
    }

    /**
     * 同じ分析エラーは同一バーで重複出力しない。
     */
    void logAnalysisWait(const datetime fromBar) {
        string reason = this.strategy.getLastError();
        if (!this.entryController.recordAnalysisWait(fromBar, reason)) {
            return;
        }

        this.logger.info("M15EaController.evaluateEntry", "M15=" + IntegerToString(fromBar)
            + " " + reason + " " + this.strategy.getHistoryStatusText());
    }

    /**
     * 初回の確定値を最大256件保持する。再保存から発注へ戻さない。
     */
    void enqueueDecision(M15EaDecisionEntity &fromDecision, const string fromDiagnostics) {
        fromDecision.decision = "SKIP";
        if (!M15EaDecisionBuilder::seal(fromDecision, this.config.digits, fromDiagnostics)) {
            this.auditStateLost = true;
        }

        if (!EaDecisionQueue::append(this.decisionQueue, fromDecision)) {
            this.auditStateLost = true;
            this.logger.error("M15EaController.enqueueDecision", "AUDIT_STATE_LOST QUEUE_OVERFLOW");
            return;
        }

        this.logDecision(fromDecision);
    }

    /**
     * DB停止時にも確定値と監査hashを記録する。
     */
    void logDecision(M15EaDecisionEntity &fromDecision) {
        this.logger.info("M15EaController.evaluateEntry", EaDecisionAudit::formatLog("M15", fromDecision));
    }
};

#endif
