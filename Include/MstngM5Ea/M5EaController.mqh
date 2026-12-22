//+------------------------------------------------------------------+
//|                                               M5EaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_CONTROLLER_MQH
#define MSTNGM5EA_CONTROLLER_MQH

#include <MstngEaCommon\Runtime\EaClock.mqh>
#include <MstngEaCommon\Runtime\EaDecisionAudit.mqh>
#include <MstngEaCommon\Runtime\EaDecisionMapper.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngEaCommon\Runtime\EaEntrySafety.mqh>
#include <MstngEaCommon\Runtime\EaEntrySubmission.mqh>
#include <MstngEaCommon\Runtime\EaPersistenceLifecycle.mqh>
#include <MstngEaCommon\Runtime\EaRunMapper.mqh>
#include <MstngEaCommon\Runtime\EaTrailController.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>
#include <MstngM5Ea\Persistence\M5EaPersistenceService.mqh>
#include <MstngM5Ea\Runtime\M5EaDecisionBuilder.mqh>
#include <MstngM5Ea\Runtime\M5EaEventTimer.mqh>
#include <MstngM5Ea\Runtime\M5EaInstanceLock.mqh>
#include <MstngM5Ea\Runtime\M5EaOperationLogger.mqh>
#include <MstngM5Ea\Strategy\M5EaStrategy.mqh>
#include <MstngM5Ea\Trade\M5EaTradePolicy.mqh>

/**
 * M5の判定と専用DBを、共通の回数管理・発注・復元へ接続する。
 * 判定の確定と保存を発注より先に行い、保護処理はEntryと独立して実行する。
 */
class M5EaController : public EaPersistenceLifecycle<M5EaConfig, M5EaOperationLogger, M5EaInstanceLock,
        M5EaPersistenceService, M5EaRunEntity, M5EaDecisionEntity, M5EaTradePolicy> {
public:
    /**
     * 発注権限のない未初期化状態を作る。
     */
    M5EaController() {
        this.initializationAttempted = false;
        this.started = false;
        this.deferredWarmup = false;
        this.timerReady = false;
        this.initializePersistenceState(PERIOD_M5);
        this.nextEntryTick = 0;
        this.lastWarmupBar = 0;
        this.lastWarmupLogTime = 0;
        this.lastWarmupLogText = "";
    }

    /**
     * 設定・排他・保存状態を準備する。初期化中に注文は送らない。
     */
    bool initialize(const string fromSymbol, const M5EaSettings &fromSettings) {
        if (this.initializationAttempted) {
            return false;
        }

        this.initializationAttempted = true;
        if (!this.config.initialize(fromSymbol, fromSettings)) {
            this.logger.error("M5EaController.initialize", this.config.lastError);
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);

        this.tradePolicy.setTrailStopLossBufferPips(this.config.trailStopLossBufferPips);

        if (!this.strategy.initialize(this.config)) {
            this.logger.error("M5EaController.initialize", this.strategy.getLastError());
            return false;
        }

        if (!this.instanceLock.acquire(this.config.lockScope)) {
            this.logger.error("M5EaController.initialize", "INSTANCE_ALREADY_LOCKED");
            this.strategy.destroy();
            return false;
        }

        EaRunMapper::initialize(this.run, this.config,
            M5EaConfig::getProgramVersion(), M5EaConfig::getStrategyVersion());
        if (StringLen(this.run.configHash) != 64 || StringLen(this.run.analysisInputHash) != 64) {
            this.logger.error("M5EaController.initialize", "CONFIG_HASH_UNAVAILABLE");
            this.strategy.destroy();
            this.instanceLock.release();
            return false;
        }

        this.started = true;
        this.trailController.initialize(this.config.symbolName, PERIOD_M5);
        this.nextEntryTick = GetTickCount64() + 1000;

        this.deferredWarmup = this.config.isBeforeTesterTradeStart(TimeCurrent())
            && PositionsTotal() == 0 && OrdersTotal() == 0;
        if (this.deferredWarmup) {
            this.logger.info("M5EaController.initialize", "PREPARING DB_AND_TIMER_DEFERRED");
        } else {
            this.recoveryStartedAt = TimeLocal();
        }

        if (!this.deferredWarmup && !this.connectAndRestore()) {
            this.logger.error("M5EaController.initialize", "DB制限状態: " + this.persistence.getLastError());
        }

        if (this.leaseLost) {
            return false;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + 5000;
        this.logger.info("M5EaController.initialize", "START " + this.config.contextKey
            + " DB=" + this.config.databaseFileName + " " + this.config.createCanonicalText());

        return true;
    }

    /**
     * 起動時の状態に合わせてイベントTimerを開始する。
     */
    bool startTimer() {
        if (!this.started) {
            return false;
        }

        if (this.deferredWarmup) {
            return true;
        }

        return this.updateEventTimer(false);
    }

    /**
     * SL保護を先に実行し、Testerだけ新規判定を行う。
     * 空のTester準備中はDBとTimerを開始せず履歴だけを確認する。
     */
    void onTick() {
        if (!this.started) {
            return;
        }

        if (this.continueDeferredWarmup()) {
            this.processTesterWarmup();
            return;
        }

        this.updateEventTimer(false);
        this.maintainPersistence();

        datetime barTime = iTime(this.config.symbolName, PERIOD_M5, 0);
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
     * Timer未開始の準備中は永続化・取引を処理しない。
     */
    void onTimer() {
        if (!this.started) {
            return;
        }

        if (this.continueDeferredWarmup()) {
            return;
        }

        this.updateEventTimer(false);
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
        this.timerReady = false;
        this.eventTimer.reset();

        if (this.started) {
            this.finishPersistence(fromReason);
            this.logger.info("M5EaController.shutdown", "STOP reason=" + IntegerToString(fromReason)
                + " runId=" + IntegerToString(this.run.id));
        }

        this.started = false;
        this.deferredWarmup = false;
        this.closePersistence();
        this.strategy.destroy();
        this.instanceLock.release();
    }

private:
    /** 再初期化による保存先の取り違えを防ぐ。 */
    bool initializationAttempted;

    /** 設定と排他取得が完了した場合true。 */
    bool started;

    /** Testerの空の準備期間だけDBとTimerの開始を保留する。通常管理へ移行後は戻さない。 */
    bool deferredWarmup;

    /** Timer設定成功状態。 */
    bool timerReady;

    /** LIVEの次回Entry評価時刻。 */
    ulong nextEntryTick;

    /** M5の新規バーごとのトレイル制御。 */
    EaTrailController<M5EaStrategySnapshot> trailController;

    /** 売買開始前に履歴を確認したM5バー。 */
    datetime lastWarmupBar;

    /** Tester準備中の履歴待ちログの最終出力時刻。 */
    datetime lastWarmupLogTime;

    /** Tester準備中の履歴待ちログの最終状態。 */
    string lastWarmupLogText;

    /** 通常管理開始後のTimer設定と再試行管理。 */
    M5EaEventTimer eventTimer;

    /** M5の分析・既存戦略判定。 */
    M5EaStrategy strategy;

    /**
     * Tester準備中は履歴確認だけを許可する。売買開始かbrokerの保有・注文で通常管理へ移る。
     * DB接続期限を移行時に一度だけ開始し、失敗後の再試行でも延長しない。
     */
    bool continueDeferredWarmup() {
        if (!this.deferredWarmup) {
            return false;
        }

        if (this.config.isBeforeTesterTradeStart(TimeCurrent())
                && this.instanceLock.isHeld() && PositionsTotal() == 0 && OrdersTotal() == 0) {
            return true;
        }

        this.deferredWarmup = false;
        this.recoveryStartedAt = TimeLocal();
        this.run.startedAt = this.recoveryStartedAt;
        this.nextMaintenanceTick = 0;
        this.logger.info("M5EaController.continueDeferredWarmup", "ACTIVATING DB_AND_TIMER");

        return false;
    }

    /**
     * 通常管理の1秒Timerを設定し、更新失敗中は新規Entryを保留する。
     * 既存ポジションのTick起点の保護はTimer復旧待ちでも止めない。
     */
    bool updateEventTimer(const bool fromFastWarmup) {
        bool resetMaintenance = false;
        this.timerReady = this.eventTimer.update(fromFastWarmup, this.logger, resetMaintenance);
        if (resetMaintenance) {
            // Timer設定失敗時もDB復旧・未保存イベントの保守待ちを解除する。
            this.nextMaintenanceTick = 0;
        }

        return this.timerReady;
    }

    /**
     * 分析成功バーの初回だけJudgeを確定し、原子的保存成功後に送信する。
     */
    void evaluateEntry() {
        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            this.processTesterWarmup();
            return;
        }

        if (!this.timerReady || !this.eventTimer.isNormalReady()
                || !this.entryController.isRestored() || !this.executorRestored || this.run.id <= 0) {
            return;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_M5, 0);
        if (barTime <= 0) {
            return;
        }

        datetime expiredBar = this.entryController.observe(barTime);
        if (expiredBar > 0) {
            M5EaDecisionEntity unavailable;
            EaDecisionMapper::initialize(unavailable, expiredBar, this.run.id, this.config);
            unavailable.reasonCode = "ANALYSIS_UNAVAILABLE";
            if (this.entryController.hasAnalysisError(expiredBar, "CURRENCY_STRENGTH_WAITING")) {
                unavailable.reasonCode = "CURRENCY_STRENGTH_WAIT_EXPIRED";
            }

            this.enqueueDecision(unavailable, "");
            this.flushDecisions();
        }

        M5EaStrategySnapshot snapshot;
        bool waiting = false;
        if (!this.entryController.evaluate(barTime, this.config.isTester, this.strategy,
                this.executor, snapshot, waiting)) {
            if (waiting) {
                this.logAnalysisWait(barTime);
            }

            return;
        }

        M5EaDecisionEntity decision;
        EaDecisionMapper::build(decision, snapshot, this.run.id, this.config, PERIOD_M5);
        this.entryController.finalize(barTime, decision, this.auditStateLost);

        if (decision.isStrategyEntry) {
            bool storageReady = !this.leaseLost && this.databaseReady && ArraySize(this.decisionQueue) == 0;
            EaEntrySafety::apply(this.config, this.executor, snapshot, decision,
                this.auditStateLost, storageReady, this.config.initialStopLossBufferPips);
        }

        if (!M5EaDecisionBuilder::seal(decision, this.config.digits, snapshot.analysisSnapshotText)) {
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
     * Tester開始前はM5バーごとの履歴準備だけを行う。
     */
    void processTesterWarmup() {
        datetime barTime = iTime(this.config.symbolName, PERIOD_M5, 0);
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
     * Tester準備中だけ、状態変化は最短1時間・同一状態は1日間隔にまとめる。
     */
    void logAnalysisWait(const datetime fromBar) {
        string reason = this.strategy.getLastError();
        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            string message = reason + " " + this.strategy.getHistoryStatusText();
            datetime now = TimeCurrent();
            long elapsedSeconds = (long)(now - this.lastWarmupLogTime);
            if (this.lastWarmupLogText != "" && elapsedSeconds >= 0 && elapsedSeconds < 86400
                    && (message == this.lastWarmupLogText || elapsedSeconds < 3600)) {
                return;
            }

            this.lastWarmupLogText = message;
            this.lastWarmupLogTime = now;
        }

        if (!this.entryController.recordAnalysisWait(fromBar, reason)) {
            return;
        }

        this.logger.info("M5EaController.evaluateEntry", "M5=" + IntegerToString(fromBar)
            + " " + reason + " " + this.strategy.getHistoryStatusText());
    }

    /**
     * 初回の確定値を最大256件保持する。再保存から発注へ戻さない。
     */
    void enqueueDecision(M5EaDecisionEntity &fromDecision, const string fromDiagnostics) {
        fromDecision.decision = "SKIP";
        if (!M5EaDecisionBuilder::seal(fromDecision, this.config.digits, fromDiagnostics)) {
            this.auditStateLost = true;
        }

        if (!EaDecisionQueue::append(this.decisionQueue, fromDecision)) {
            this.auditStateLost = true;
            this.logger.error("M5EaController.enqueueDecision", "AUDIT_STATE_LOST QUEUE_OVERFLOW");
            return;
        }

        this.logDecision(fromDecision);
    }

    /**
     * DB停止時にも確定値と監査hashを記録する。
     */
    void logDecision(M5EaDecisionEntity &fromDecision) {
        this.logger.info("M5EaController.evaluateEntry", EaDecisionAudit::formatLog("M5", fromDecision));
    }
};

#endif
