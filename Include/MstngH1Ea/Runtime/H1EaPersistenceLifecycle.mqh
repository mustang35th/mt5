//+------------------------------------------------------------------+
//|                                     H1EaPersistenceLifecycle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EAPERSISTENCELIFECYCLE_MQH
#define MSTNGH1EA_RUNTIME_H1EAPERSISTENCELIFECYCLE_MQH

#include <Mstng\Database\Service\H1EaPersistenceService.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngH1Ea\Config\H1EaConfig.mqh>
#include <MstngH1Ea\Runtime\H1EaClock.mqh>
#include <MstngH1Ea\Runtime\H1EaEntryState.mqh>
#include <MstngH1Ea\Runtime\H1EaInstanceLock.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Trade\H1EaTradeExecutor.mqh>

/**
 * H1単独・全通貨のDB接続、Run管理、判定回数と取引の復元、終了時監査を共通管理する。
 */
class H1EaPersistenceLifecycle {
protected:
    /**
     * DBを再接続し、初回だけRun・消費済みSKIP・保護状態を復元する。
     */
    bool connectAndRestore() {
        if (this.leaseLost) {
            return false;
        }

        if (this.run.id == 0 && TimeLocal() >= this.lockAcquiredAt + 60) {
            this.leaseLost = true;
            this.logger.error("H1EaController.connectAndRestore", "INITIAL_DB_RECOVERY_DEADLINE_EXPIRED");
            return false;
        }

        if (!this.persistence.open(this.config.databaseFileName, this.run.id == 0 && !this.persistencePreparation)) {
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

        if (!this.countsRestored) {
            long referenceTimes[];
            string sides[];
            int counts[];
            bool hasGap = false;
            if (!this.persistence.loadSignalCounts(this.config.contextKey, referenceTimes, sides, counts)
                    || !this.entryState.restore(referenceTimes, sides, counts)
                    || !this.persistence.hasAuditGap(this.config.contextKey, hasGap)) {
                return false;
            }

            this.auditStateLost = hasGap;

            if (!this.persistencePreparation) {
                datetime currentBar = iTime(this.config.symbolName, PERIOD_H1, 0);
                if (currentBar <= 0) {
                    return false;
                }

                H1EaDecisionEntity savedDecision;
                bool found = false;
                if (currentBar > 0 && !this.persistence.loadDecision(this.config.contextKey,
                        currentBar, savedDecision, found)) {
                    return false;
                }

                if (found) {
                    this.entryState.finalize(currentBar);
                }
            }
            this.countsRestored = true;
        }

        if (!this.executorInitialized) {
            if (!this.executor.initialize(this.config.symbolName, this.config.magicNumber,
                    this.config.pipSize, this.config.tickSize, this.run.id, this.run.runUid,
                    this.config.contextKey, GetPointer(this.persistence))) {
                return false;
            }

            this.executorInitialized = true;
        }

        datetime blockedBar = 0;
        if (!this.persistence.loadCrossBlockedBar(this.config.contextKey, blockedBar)) {
            return false;
        }

        this.executor.setBlockedEntryBar(blockedBar);
        this.restoredBlockedBar = blockedBar;

        if (this.persistencePreparation) {
            this.databaseReady = this.executor.restoreFromDatabase();
            return this.databaseReady;
        }

        this.databaseReady = true;
        this.updateManagementAuthority();
        this.executor.flushPendingEvents();
        this.executor.reconcile();

        return true;
    }

    /**
     * 通常10秒、空のTester準備中だけ30秒ごとにLeaseを更新する。
     * 通常のDB再試行は最短5秒間隔とする。
     */
    void maintainPersistence(const bool fromFastWarmup = false) {
        if (this.scheduledTickWarmup) {
            this.updateManagementAuthority();
            return;
        }

        int heartbeatSeconds = 10;
        ulong maintenanceMilliseconds = 5000;
        if (fromFastWarmup) {
            heartbeatSeconds = 30;
            maintenanceMilliseconds = 30000;
        }

        datetime now = TimeLocal();
        if (this.run.id > 0 && this.run.leaseExpiresAt <= now && !this.leaseLost) {
            this.leaseLost = true;
            this.logger.error("H1EaController.maintainPersistence", "LEASE_EXPIRED: broker SL以外の操作を停止");
        }

        bool heartbeatDue = (this.databaseReady || (this.persistencePreparation && this.run.id > 0)) && !this.leaseLost
            && now >= this.run.heartbeatAt + heartbeatSeconds;
        if (heartbeatDue && !this.persistence.heartbeat(this.run, now)) {
            if (!this.persistence.hasLease(this.run.id, now)
                    && this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                this.leaseLost = true;
            }
            this.databaseReady = false;
            this.logger.error("H1EaController.maintainPersistence", "HEARTBEAT_FAILED");
        }

        this.updateManagementAuthority();
        if (H1EaClock::milliseconds() < this.nextMaintenanceTick) {
            return;
        }

        this.nextMaintenanceTick = H1EaClock::milliseconds() + maintenanceMilliseconds;
        if (!this.databaseReady && !this.leaseLost) {
            this.connectAndRestore();
        }

        if (this.persistencePreparation && !this.protectionEnabled) {
            return;
        }

        if (this.databaseReady) {
            this.flushDecisions();
            if (this.executorInitialized) {
                this.executor.flushPendingEvents();
            }
        }
    }

    /**
     * Lockと既知Leaseの両方が有効な期間だけ保護操作を許可する。
     */
    void updateManagementAuthority() {
        if (!this.executorInitialized) {
            return;
        }

        datetime expires = (datetime)this.run.leaseExpiresAt;
        if (this.leaseLost || this.scheduledTickWarmup
                || (this.persistencePreparation && !this.protectionEnabled)) {
            expires = 0;
        }
        this.executor.setManagementAuthority(this.instanceLock.isHeld(), expires);
    }

    /**
     * Judge回数・Entryを再評価せず、最初の確定値だけをFIFOで保存する。
     */
    void flushDecisions() {
        if (!this.databaseReady || this.leaseLost || this.run.id <= 0) {
            return;
        }

        if (!EaDecisionQueue::flush(this.decisionQueue, this.run.id, this.persistence)) {
            this.databaseReady = false;
            this.logger.error("H1EaController.flushDecisions", this.persistence.getLastError());
        }
    }

    /**
     * 保護開始後の終了時に最終照合し、未保存明細を成功扱いせずRunを閉じる。
     */
    void finishPersistence(const int fromReason) {
        this.flushDecisions();
        bool tradeQueueSaved = true;
        if (this.executorInitialized) {
            tradeQueueSaved = this.executor.flushPendingEvents();
            // 注文を送らない最終照合を行い、決済明細の未完了も検出する。
            this.executor.reconcile();
            tradeQueueSaved = this.executor.flushPendingEvents() && tradeQueueSaved;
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
            this.logger.error("H1EaController.shutdown", errorText);
        } else if (this.executorInitialized && this.executor.hasPendingDealAudit()) {
            status = "FAILED";
            errorText = "DEAL_AUDIT_PENDING: 約定明細の保存確認が未完了です。同contextで履歴再照合が必要です";
            this.logger.error("H1EaController.shutdown", errorText);
        }

        if (this.run.id > 0 && !this.persistence.finishRun(this.run.id, status, errorText)) {
            this.logger.error("H1EaController.shutdown", "RUN_END_UNSAVED " + errorText);
        }
        this.logger.info("H1EaController.shutdown", "STOP reason=" + IntegerToString(fromReason));
    }

    /** 有効設定。 */
    H1EaConfig config;

    /** DBに依存しない運用ログ。 */
    H1EaOperationLogger logger;

    /** DB障害中も保持する排他Lock。 */
    H1EaInstanceLock instanceLock;

    /** Runと取引の永続化。 */
    H1EaPersistenceService persistence;

    /** 今回のRunと最後に確認したLease。 */
    H1EaRunEntity run;

    /** brokerとの取引整合。 */
    H1EaTradeExecutor executor;

    /** トレイルとは分離したEntry消費状態。 */
    H1EaEntryState entryState;

    /** 保存だけを再試行する確定SKIP。上限256件。 */
    H1EaDecisionEntity decisionQueue[];

    /** 全通貨の起動成功と親Timer開始後に保護処理だけを許可する。 */
    bool protectionEnabled;

    /** 外部巡回モード。子のTimer・通常イベント・通常Entry入口を無効にする。 */
    bool persistencePreparation;

    /** 再起動から復元した同一バー反転禁止。 */
    datetime restoredBlockedBar;

    /** 現在DBを利用可能。 */
    bool databaseReady;

    /** 全回数の復元完了。 */
    bool countsRestored;

    /** Executorへ依存を設定済み。 */
    bool executorInitialized;

    /** 既知の監査欠落では新規Entryを永久停止する。 */
    bool auditStateLost;

    /** 失効したLeaseを同じRunで復活させない。 */
    bool leaseLost;

    /** 全通貨TesterのTick準備予約。通常Leaseへ戻るまでbroker権限を停止する。 */
    bool scheduledTickWarmup;

    /** 次のDB再接続・キュー処理時刻。 */
    ulong nextMaintenanceTick;

    /** 初回DB接続待ちの安全期限の基準。 */
    datetime lockAcquiredAt;
};

#endif
