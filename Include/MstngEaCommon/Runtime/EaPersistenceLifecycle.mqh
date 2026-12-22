//+------------------------------------------------------------------+
//|                                       EaPersistenceLifecycle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAPERSISTENCELIFECYCLE_MQH
#define MSTNGEACOMMON_RUNTIME_EAPERSISTENCELIFECYCLE_MQH

#include <Mstng\Util\TimeUtil.mqh>
#include <MstngEaCommon\Runtime\EaClock.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngEaCommon\Runtime\EaEntryController.mqh>
#include <MstngEaCommon\Runtime\EaTradeExecutor.mqh>

/**
 * M5・M15のEAごとにDB接続とRunの管理権を保持し、再接続・未保存記録の再試行・終了を扱う。
 * 初回接続の起算時刻とエントリーの開始条件は各Controllerが決める。
 */
template<typename ConfigType, typename LoggerType, typename LockType, typename StoreType,
        typename RunType, typename DecisionType, typename PolicyType>
class EaPersistenceLifecycle {
protected:
    /**
     * Controllerの生成時に一度だけ呼び、管理権のない状態で開始する。
     */
    void initializePersistenceState(const ENUM_TIMEFRAMES fromPeriod) {
        this.timeFrame = fromPeriod;
        this.controllerName = TimeUtil::convertTimeFrameToString(fromPeriod) + "EaController";
        this.databaseReady = false;
        this.executorInitialized = false;
        this.executorRestored = false;
        this.auditStateLost = false;
        this.leaseLost = false;
        this.recoveryStartedAt = 0;
        this.nextMaintenanceTick = 0;
    }

    /**
     * 初回だけ回数・判定バー・取引を復元し、再接続でも再送しない。
     */
    bool connectAndRestore() {
        if (this.leaseLost) {
            return false;
        }

        if (this.run.id == 0 && TimeLocal() >= this.recoveryStartedAt + 60) {
            this.leaseLost = true;
            this.logger.error(this.controllerName + ".connectAndRestore", "INITIAL_DB_RECOVERY_DEADLINE_EXPIRED");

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

        if (!this.entryController.restore(this.persistence, this.config, this.timeFrame, this.auditStateLost)) {
            return false;
        }

        if (!this.restoreExecutor()) {
            return false;
        }

        this.databaseReady = true;

        this.updateManagementAuthority();
        this.executor.flushPendingEvents();
        this.executor.reconcile();

        return true;
    }

    /**
     * 10秒でLease更新、5秒でDB再接続・未保存監査を再試行する。
     */
    void maintainPersistence() {
        int heartbeatSeconds = 10;
        ulong maintenanceMilliseconds = 5000;

        datetime now = TimeLocal();
        if (this.run.id > 0 && this.run.leaseExpiresAt <= now && !this.leaseLost) {
            this.leaseLost = true;
            this.logger.error(this.controllerName + ".maintainPersistence", "LEASE_EXPIRED");
        }

        if (this.databaseReady && !this.leaseLost && now >= this.run.heartbeatAt + heartbeatSeconds) {
            if (!this.persistence.heartbeat(this.run, now)) {
                if (!this.persistence.hasLease(this.run.id, now)
                        && this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                    this.leaseLost = true;
                }

                this.databaseReady = false;
                this.logger.error(this.controllerName + ".maintainPersistence", "HEARTBEAT_FAILED");
            }
        }

        this.updateManagementAuthority();

        if (EaClock::milliseconds() < this.nextMaintenanceTick) {
            return;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + maintenanceMilliseconds;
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
     * Judgeを再評価せず、確定SKIPだけをFIFOで保存する。
     */
    void flushDecisions() {
        if (!this.databaseReady || this.leaseLost || this.run.id <= 0) {
            return;
        }

        if (!EaDecisionQueue::flush(this.decisionQueue, this.run.id, this.persistence)) {
            this.databaseReady = false;
            this.logger.error(this.controllerName + ".flushDecisions", this.persistence.getLastError());
        }
    }

    /**
     * 終了時は判定を保存し、約定照合の前後でイベントを保存してから管理権を解除する。
     * 未保存記録や未照合の約定があればRunに失敗理由を残す。
     */
    void finishPersistence(const int fromReason) {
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
            this.logger.error(this.controllerName + ".shutdown", errorText);
        }

        if (this.run.id > 0 && !this.persistence.finishRun(this.run.id, status, errorText)) {
            this.logger.error(this.controllerName + ".shutdown", "RUN_END_UNSAVED " + this.persistence.getLastError());
        }
    }

    /**
     * 初期化途中でも開いているDBを閉じる。排他は各EAが分析解放後に返す。
     */
    void closePersistence() {
        this.databaseReady = false;
        this.persistence.close();
    }

    /** DBとRunが使用可能な場合true。 */
    bool databaseReady;

    /** 共通実行部の接続完了状態。 */
    bool executorInitialized;

    /** 初回の取引復元完了。M5のEntry開始条件に使用する。 */
    bool executorRestored;

    /** 消費回数または監査情報の欠落がある場合true。 */
    bool auditStateLost;

    /** 一度失効した管理権は同Run内で復活させない。 */
    bool leaseLost;

    /** 初回復旧の起算時刻。M5はDB接続開始時、M15は排他取得時。 */
    datetime recoveryStartedAt;

    /** 次回DB再接続・保存の試行時刻。 */
    ulong nextMaintenanceTick;

    /** EAごとの有効設定。 */
    ConfigType config;

    /** 時間足別の運用ログ。 */
    LoggerType logger;

    /** 同一scopeの排他ハンドル。 */
    LockType instanceLock;

    /** EA専用DBと共通TradeStoreの接続。 */
    StoreType persistence;

    /** 今回のLease所有Run。 */
    RunType run;

    /** 時間足に依存しない発注・保護・復元。 */
    EaTradeExecutor executor;

    /** 時間足固有のトレイル・理由・識別子。 */
    PolicyType tradePolicy;

    /** バーごとの分析・再試行・判定回数の管理。 */
    EaEntryController<DecisionType> entryController;

    /** 確定したSKIPの保存待ち。遅延発注に使わない。 */
    DecisionType decisionQueue[];

private:
    /**
     * 実行部の初期化後にDB復元だけが失敗した場合は、初期化を繰り返さず復元から再試行する。
     */
    bool restoreExecutor() {
        if (!this.executorInitialized) {
            EaTradeProfile profile;
            PolicyType::profile(profile);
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
        this.executorRestored = true;

        return true;
    }

    /** 判定バー復元用の基準足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 各EAの既存ログ出力元。 */
    string controllerName;
};

#endif
