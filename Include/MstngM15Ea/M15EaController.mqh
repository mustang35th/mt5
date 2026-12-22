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
#include <MstngEaCommon\Runtime\EaEntryController.mqh>
#include <MstngEaCommon\Runtime\EaEntrySafety.mqh>
#include <MstngEaCommon\Runtime\EaEntrySubmission.mqh>
#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaRunMapper.mqh>
#include <MstngEaCommon\Runtime\EaTradeExecutor.mqh>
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
class M15EaController {
public:
    /**
     * 発注権限のない未初期化状態を作る。
     */
    M15EaController() {
        this.initializationAttempted = false;
        this.started = false;
        this.databaseReady = false;
        this.executorInitialized = false;
        this.auditStateLost = false;
        this.leaseLost = false;
        this.lockAcquiredAt = 0;
        this.nextMaintenanceTick = 0;
        this.nextEntryTick = 0;
        this.lastTrailObservedBar = 0;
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

        this.lockAcquiredAt = TimeLocal();

        EaRunMapper::initialize(this.run, this.config,
            M15EaConfig::getProgramVersion(), M15EaConfig::getStrategyVersion());
        if (StringLen(this.run.configHash) != 64 || StringLen(this.run.analysisInputHash) != 64) {
            this.logger.error("M15EaController.initialize", "CONFIG_HASH_UNAVAILABLE");
            this.strategy.destroy();
            this.instanceLock.release();
            return false;
        }

        this.started = true;
        this.lastTrailObservedBar = iTime(this.config.symbolName, PERIOD_M15, 0);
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
            this.processTrail(barTime);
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
            this.flushDecisions();
            bool tradeQueueSaved = true;
            if (this.executorInitialized) {
                tradeQueueSaved = this.executor.flushPendingEvents();
                this.executor.reconcile();
                tradeQueueSaved = this.executor.flushPendingEvents() && tradeQueueSaved;
                this.executor.setManagementAuthority(false, 0);
            }

            string status = "STOPPED";
            string errorText = "";
            if (fromReason == REASON_INITFAILED) {
                status = "FAILED";
                errorText = "INITIALIZATION_FAILED";
            }
            if (ArraySize(this.decisionQueue) > 0 || !tradeQueueSaved || this.auditStateLost) {
                status = "FAILED";
                errorText = "AUDIT_STATE_LOST: 未保存Decision/Eventを完全復元できません";
            } else if (this.executorInitialized && this.executor.hasPendingDealAudit()) {
                status = "FAILED";
                errorText = "DEAL_AUDIT_PENDING: 同contextで約定履歴の再照合が必要です";
            }

            if (errorText != "") {
                this.logger.error("M15EaController.shutdown", errorText);
            }

            if (this.run.id > 0 && !this.persistence.finishRun(this.run.id, status, errorText)) {
                this.logger.error("M15EaController.shutdown", "RUN_END_UNSAVED " + this.persistence.getLastError());
            }
            this.logger.info("M15EaController.shutdown", "STOP reason=" + IntegerToString(fromReason));
        }

        this.started = false;
        this.databaseReady = false;
        this.persistence.close();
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

    /** DBとRunが使用可能な場合true。 */
    bool databaseReady;

    /** 共通実行部の接続完了状態。 */
    bool executorInitialized;

    /** 消費回数または監査情報の欠落がある場合true。 */
    bool auditStateLost;

    /** 一度失効した管理権は同Run内で復活させない。 */
    bool leaseLost;

    /** 排他取得時刻。初回DB復旧の期限に使う。 */
    datetime lockAcquiredAt;

    /** 次回DB再接続・保存の試行時刻。 */
    ulong nextMaintenanceTick;

    /** LIVEの次回Entry評価時刻。 */
    ulong nextEntryTick;

    /** 最後に観測したトレイル用M15バー。 */
    datetime lastTrailObservedBar;

    /** 売買開始前に履歴を確認したM15バー。 */
    datetime lastWarmupBar;

    /** M15専用の設定。 */
    M15EaConfig config;

    /** M15専用運用ログ。 */
    M15EaOperationLogger logger;

    /** M15同一scopeの排他ハンドル。 */
    M15EaInstanceLock instanceLock;

    /** M15専用DBと共通TradeStoreの接続。 */
    M15EaPersistenceService persistence;

    /** 今回のLease所有Run。 */
    M15EaRunEntity run;

    /** M15の分析・既存戦略判定。 */
    M15EaStrategy strategy;

    /** 時間足に依存しない発注・保護・復元。 */
    EaTradeExecutor executor;

    /** M15固有のトレイル・理由・識別子。 */
    M15EaTradePolicy tradePolicy;

    /** バーごとの分析・再試行・判定回数の管理。 */
    EaEntryController<M15EaDecisionEntity> entryController;

    /** 確定したSKIPの保存待ち。遅延発注に使わない。 */
    M15EaDecisionEntity decisionQueue[];

    /**
     * 初回だけ回数・判定バー・取引を復元し、再接続でも再送しない。
     */
    bool connectAndRestore() {
        if (this.leaseLost) {
            return false;
        }

        if (this.run.id == 0 && TimeLocal() >= this.lockAcquiredAt + 60) {
            this.leaseLost = true;
            this.logger.error("M15EaController.connectAndRestore", "INITIAL_DB_RECOVERY_DEADLINE_EXPIRED");
            return false;
        }

        if (!this.persistence.open(this.config.databaseFileName, this.run.id == 0)) {
            return false;
        }

        if (this.run.id == 0 && !this.persistence.acquireRun(this.run)) {
            if (this.persistence.getLastError() == "RUN_CONTEXT_ALREADY_ACTIVE") {
                this.leaseLost = true;
            }
            return false;
        }

        if (!this.persistence.hasLease(this.run.id, TimeLocal())) {
            if (this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                this.leaseLost = true;
            }
            return false;
        }

        if (!this.entryController.restore(this.persistence, this.config, PERIOD_M15, this.auditStateLost)) {
            return false;
        }

        if (!this.executorInitialized) {
            EaTradeProfile profile;
            M15EaTradePolicy::profile(profile);
            if (!this.executor.initialize(this.config.symbolName, this.config.magicNumber,
                    this.config.pipSize, this.config.tickSize, this.run.id, this.run.runUid,
                    this.config.contextKey, GetPointer(this.persistence), profile, GetPointer(this.tradePolicy))) {
                return false;
            }

            this.executor.setRequireCurrentQuote(true);
            this.executorInitialized = true;
        }

        datetime blockedBar = 0;
        if (!this.persistence.loadCrossBlockedBar(this.config.contextKey, blockedBar)
                || !this.executor.restoreFromDatabase()) {
            return false;
        }

        this.executor.setBlockedEntryBar(blockedBar);
        this.databaseReady = true;

        this.updateManagementAuthority();
        this.executor.flushPendingEvents();
        this.executor.reconcile();

        return true;
    }

    /**
     * 10秒でLease更新、5秒でDB再接続・未保存監査の再試行を行う。
     */
    void maintainPersistence() {
        datetime now = TimeLocal();
        if (this.run.id > 0 && this.run.leaseExpiresAt <= now && !this.leaseLost) {
            this.leaseLost = true;
            this.logger.error("M15EaController.maintainPersistence", "LEASE_EXPIRED");
        }

        if (this.databaseReady && !this.leaseLost && now >= this.run.heartbeatAt + 10) {
            if (!this.persistence.heartbeat(this.run, now)) {
                if (!this.persistence.hasLease(this.run.id, now)
                        && this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                    this.leaseLost = true;
                }
                this.databaseReady = false;
                this.logger.error("M15EaController.maintainPersistence", "HEARTBEAT_FAILED");
            }
        }

        this.updateManagementAuthority();

        if (EaClock::milliseconds() < this.nextMaintenanceTick) {
            return;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + 5000;
        if (!this.databaseReady && !this.leaseLost) {
            this.connectAndRestore();
        }

        if (this.databaseReady) {
            this.flushDecisions();
            if (this.executorInitialized) {
                this.executor.flushPendingEvents();
            }
        }
    }

    /**
     * OS排他と有効なLeaseの両方を共通処理へ渡す。
     */
    void updateManagementAuthority() {
        if (this.executorInitialized) {
            datetime expires = (datetime)this.run.leaseExpiresAt;
            if (this.leaseLost) {
                expires = 0;
            }

            this.executor.setManagementAuthority(this.instanceLock.isHeld(), expires);
        }
    }

    /**
     * 新しいM15バーでトレイルだけを評価し、シグナル回数は消費しない。
     */
    void processTrail(const datetime fromBarTime) {
        if (fromBarTime <= 0 || fromBarTime == this.lastTrailObservedBar) {
            return;
        }

        this.lastTrailObservedBar = fromBarTime;
        if (!this.executor.isTrailEligible(fromBarTime)) {
            return;
        }

        M15EaStrategySnapshot snapshot;
        if (this.strategy.analyze(snapshot)) {
            if (snapshot.barTime != fromBarTime
                    || iTime(this.config.symbolName, PERIOD_M15, 0) != fromBarTime) {
                return;
            }

            this.executor.evaluateTrail(fromBarTime, this.strategy.getWave());
        } else {
            this.executor.evaluateTrail(fromBarTime, NULL, this.strategy.getLastError());
        }

        this.executor.processPending(fromBarTime);
    }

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
     * Judgeを再評価せず、確定SKIPだけをFIFOで保存する。
     */
    void flushDecisions() {
        if (!this.databaseReady || this.leaseLost || this.run.id <= 0) {
            return;
        }

        if (!EaDecisionQueue::flush(this.decisionQueue, this.run.id, this.persistence)) {
            this.databaseReady = false;
            this.logger.error("M15EaController.flushDecisions", this.persistence.getLastError());
        }
    }

    /**
     * DB停止時にも確定値と監査hashを記録する。
     */
    void logDecision(M15EaDecisionEntity &fromDecision) {
        this.logger.info("M15EaController.evaluateEntry", EaDecisionAudit::formatLog("M15", fromDecision));
    }
};

#endif
