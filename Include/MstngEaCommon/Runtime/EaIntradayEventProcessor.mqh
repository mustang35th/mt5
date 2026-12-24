//+------------------------------------------------------------------+
//|                                     EaIntradayEventProcessor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAINTRADAYEVENTPROCESSOR_MQH
#define MSTNGEACOMMON_RUNTIME_EAINTRADAYEVENTPROCESSOR_MQH

#include <MstngEaCommon\Runtime\EaClock.mqh>
#include <MstngEaCommon\Runtime\EaDecisionMapper.mqh>
#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaIntradayEntry.mqh>
#include <MstngEaCommon\Runtime\EaRunMapper.mqh>
#include <MstngEaCommon\Runtime\EaTrailController.mqh>

/**
 * M5・M15の起動と終了、Tick保護・Timer保守・Tester履歴準備を順序どおり実行する。
 */
template<typename ConfigType, typename LoggerType, typename LockType, typename StoreType,
        typename RunType, typename DecisionType, typename PolicyType, typename StrategyType,
        typename SnapshotType, typename DecisionBuilder>
class EaIntradayEventProcessor : public EaIntradayEntry<ConfigType, LoggerType, LockType, StoreType,
        RunType, DecisionType, PolicyType, StrategyType, SnapshotType, DecisionBuilder> {
public:
    /**
     * 開始済みで準備が完了したTickだけを処理する。
     */
    void onTick() {
        if (!this.started || !this.prepareEvent(true)) {
            return;
        }

        this.processTick();
    }

    /**
     * 開始済みで準備が完了したTimerだけを処理する。
     */
    void onTimer() {
        if (!this.started || !this.prepareEvent(false)) {
            return;
        }

        this.processTimer();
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
     * 親Timer向けに銘柄だけを登録する。排他やDBは時間足固有のinitializeで取得する。
     */
    bool initializePreparation(const string fromSymbol) {
        if (this.initializationAttempted || fromSymbol == "") {
            return false;
        }

        this.config.symbolName = fromSymbol;

        return true;
    }

    /**
     * 親の通知振り分けに使う。
     */
    string getSymbolName() const { return this.config.symbolName; }

    /**
     * 全通貨の起動時に、排他とRunの双方が取得済みであることを確認する。
     * 価格履歴が未同期の場合は復元完了まで新規判定だけを待たせる。
     */
    bool canEnableProtection() {
        return this.started && this.instanceLock.isHeld() && !this.leaseLost
            && this.run.id > 0 && this.run.leaseExpiresAt > TimeLocal();
    }

    /**
     * 全銘柄の起動成功後に親から保護処理を許可する。
     */
    void enableProtection() {
        this.scheduledProtection = true;
    }

    /**
     * 旧時間足の管理専用Controllerでは判定を有効にしない。
     */
    void enableEntry() {
        this.scheduledEntry = this.scheduledProtection && !this.config.protectionOnly;
    }

    /**
     * 取引照合の前に接続と管理権を保守する。
     */
    void processPersistencePreparation() {
        if (this.started) {
            this.maintainPersistence();
        }
    }

    /**
     * 親の周期変更後に保守を再開する。
     */
    void resetScheduledMaintenance() {
        this.nextMaintenanceTick = 0;
    }

    /**
     * 未処理の変更・決済を分析より優先する。
     */
    void processProtection(const datetime fromBar) {
        if (this.scheduledProtection && this.executorInitialized) {
            this.updateManagementAuthority();
            this.executor.reconcile();
            this.executor.processPending(fromBar);
            if (!this.executor.isTrailEligible(fromBar)) {
                this.trailController.observe(fromBar);
            }
        }
    }

    /**
     * 旧時間足の管理中は自前のTimer更新やエントリーを実行しない。
     */
    void processExternalProtection() {
        this.maintainPersistence();
        if (this.executorInitialized) {
            datetime bar = iTime(this.config.symbolName, this.timeFrame, 0);
            this.updateManagementAuthority();
            this.executor.reconcile();
            this.executor.processPending(bar);
            this.trailController.processTrail(bar, this.strategy, this.executor);
        }
    }

    /**
     * 表示・診断は復元状態と取引状態を別々に照会する。
     */
    bool isScheduledReady() {
        return this.databaseReady && this.executorRestored && !this.leaseLost;
    }

    /**
     * 分析用の履歴がそろったか返す。
     */
    bool hasScheduledHistory() {
        return this.strategy.isHistoryPrepared();
    }

    /**
     * 復元済みの保有・発注中・復旧待ちを返す。
     */
    bool hasScheduledTrade() {
        return this.executorRestored && this.executor.hasActiveTrade();
    }

    /**
     * 元の時間足でまだ保護・照合が必要か返す。
     */
    bool hasManagedWork() {
        return !this.databaseReady || !this.executorRestored || this.leaseLost
            || this.executor.hasActiveTrade() || this.executor.hasUnsavedEvents();
    }

    /**
     * 管理権と復元の完了後に限り、未確定の足を巡回候補にする。
     */
    datetime getPendingEntryBar() {
        if (!this.scheduledEntry || !this.canEnableProtection() || !this.databaseReady
                || !this.executorRestored || !this.entryController.isRestored()
                || EaClock::milliseconds() < this.nextScheduledCheck) {
            return 0;
        }

        datetime bar = iTime(this.config.symbolName, this.timeFrame, 0);
        if (this.entryController.isFinalized(bar)) {
            return 0;
        }

        return bar;
    }

    /**
     * 開始前は履歴だけを準備し、判定時は単体版と同じ確定・保存・送信順を使う。
     */
    void processScheduledEntry(const datetime fromBar, const double fromBufferPips) {
        if (fromBar <= 0 || fromBar != this.getPendingEntryBar()) {
            return;
        }

        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            this.processTesterWarmup();
            this.nextScheduledCheck = EaClock::milliseconds() + 1000;

            return;
        }

        this.nextScheduledCheck = EaClock::milliseconds() + 30000;
        if (this.config.isTester) {
            this.nextScheduledCheck = EaClock::milliseconds() + 1000;
        }

        this.evaluateCurrentBar(fromBufferPips);
    }

    /**
     * トレイル未処理の保有通貨だけを重い分析の候補にする。
     */
    datetime getPendingTrailBar() {
        if (!this.scheduledProtection || !this.executorInitialized) {
            return 0;
        }

        datetime bar = iTime(this.config.symbolName, this.timeFrame, 0);
        if (this.trailController.isPending(bar) && this.executor.isTrailEligible(bar)) {
            return bar;
        }

        return 0;
    }

    /**
     * 保有のない足も単体版と同じく観測済みにする。
     */
    void processScheduledTrail(const datetime fromBar) {
        if (this.scheduledProtection && this.executorInitialized && fromBar > 0
                && fromBar == iTime(this.config.symbolName, this.timeFrame, 0)) {
            this.trailController.processTrail(fromBar, this.strategy, this.executor);
        }
    }

    /**
     * 親が銘柄省略時に保存済みの識別子を照合する。
     */
    bool matchesTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        return this.executorInitialized && this.executor.matchesTradeTransaction(fromTransaction, fromRequest, fromResult);
    }

    /**
     * 親が特定した銘柄の通知を記録し、照合は次回の保護巡回へ委ねる。
     */
    void queueTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (!this.executorInitialized) {
            return;
        }

        MqlTradeTransaction transaction = fromTransaction;
        if (transaction.type != TRADE_TRANSACTION_REQUEST && transaction.symbol == "") {
            transaction.symbol = this.config.symbolName;
        }

        this.executor.observeTradeTransaction(transaction, fromRequest, fromResult);
    }

    /**
     * 帰属不明の通知を次の照合対象に含める。
     */
    void requestTradeReconciliation() {
        if (this.executorInitialized) {
            this.executor.requestReconciliation();
        }
    }

protected:
    /**
     * 初期化試行前の共通イベント状態を設定する。
     */
    EaIntradayEventProcessor() {
        this.scheduledEntry = false;
        this.scheduledProtection = false;
        this.nextScheduledCheck = 0;
        this.initializationAttempted = false;
        this.started = false;
        this.nextEntryTick = 0;
        this.lastWarmupBar = 0;
    }

    /**
     * 失敗した場合も同じControllerで初期化を繰り返さない。
     */
    bool beginInitialization() {
        if (this.initializationAttempted) {
            return false;
        }

        this.initializationAttempted = true;

        return true;
    }

    /**
     * 戦略の初期化後に排他を確保し、Run情報とトレイルを準備する。
     * M15は排他取得直後、M5は遅延準備の解除時または即時接続前に復旧期限を起算する。
     */
    bool prepareRun() {
        if (!this.instanceLock.acquire(this.config.lockScope)) {
            this.logger.error(this.controllerName + ".initialize", "INSTANCE_ALREADY_LOCKED");
            this.strategy.destroy();

            return false;
        }

        if (this.timeFrame == PERIOD_M15) {
            this.recoveryStartedAt = TimeLocal();
        }

        EaRunMapper::initialize(this.run, this.config,
            ConfigType::getProgramVersion(), ConfigType::getStrategyVersion());
        this.run.sessionUid = this.config.parentSessionUid;
        if (StringLen(this.run.configHash) != 64 || StringLen(this.run.analysisInputHash) != 64) {
            this.logger.error(this.controllerName + ".initialize", "CONFIG_HASH_UNAVAILABLE");
            this.strategy.destroy();
            this.instanceLock.release();

            return false;
        }

        this.started = true;
        this.trailController.initialize(this.config.symbolName, this.timeFrame);
        this.nextEntryTick = GetTickCount64() + 1000;

        return true;
    }

    /**
     * M5の遅延準備中だけ接続を保留する。管理権を失った場合は開始を認めない。
     */
    bool startPersistence(const bool fromDeferred) {
        if (!fromDeferred && !this.connectAndRestore()) {
            this.logger.error(this.controllerName + ".initialize", "DB制限状態: " + this.persistence.getLastError());
        }

        if (this.leaseLost) {
            return false;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + 5000;
        this.logger.info(this.controllerName + ".initialize", "START " + this.config.contextKey
            + " DB=" + this.config.databaseFileName + " " + this.config.createCanonicalText());

        return true;
    }

    /**
     * Timerの停止後、開始済みのRunだけを最終照合し、従来の終了ログを残す。
     */
    void stopRun(const int fromReason) {
        if (this.started) {
            this.finishPersistence(fromReason);
            string message = "STOP reason=" + IntegerToString(fromReason);
            if (this.timeFrame == PERIOD_M5) {
                message += " runId=" + IntegerToString(this.run.id);
            }

            this.logger.info(this.controllerName + ".shutdown", message);
        }

        this.started = false;
    }

    /**
     * 初期化途中の失敗時にも保存先、戦略、インスタンスロックの順に解放する。
     */
    void releaseRun() {
        this.closePersistence();
        this.strategy.destroy();
        this.instanceLock.release();
    }

    /**
     * 追加の準備が必要な時間足だけが上書きする。
     * @param fromTick Tickの場合true、Timerの場合false。
     */
    virtual bool prepareEvent(const bool fromTick) {
        return true;
    }

    /**
     * 保護処理後、Testerだけ同じTickで判定する。
     */
    void processTick() {
        this.maintainPersistence();

        datetime barTime = iTime(this.config.symbolName, this.timeFrame, 0);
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
     * 保存と照合の後、LIVEの判定間隔を30秒に保つ。
     */
    void processTimer() {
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
     * Tester開始前は判定バーごとの履歴準備だけを行う。
     */
    void processTesterWarmup() {
        datetime barTime = iTime(this.config.symbolName, this.timeFrame, 0);
        if (barTime <= 0 || barTime == this.lastWarmupBar) {
            return;
        }

        this.lastWarmupBar = barTime;
        if (!this.strategy.prepareHistory(this.config.testerTradeStartTime)) {
            this.logAnalysisWait(barTime);
        }
    }

    /**
     * テスター開始前は履歴準備だけを行い、開始後は判定に必要な復旧状態を確認する。
     * @param fromExecutorReady M5は復旧完了、M15は初期化完了。
     * @param fromTimerReady M5のタイマー更新が成功している場合true。M15は通常周期のみ確認する。
     */
    bool canEvaluateEntry(const EaEventTimer &fromTimer, const bool fromExecutorReady,
            const bool fromTimerReady = true) {
        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            this.processTesterWarmup();

            return false;
        }

        return fromTimerReady && fromTimer.isNormalReady() && this.entryController.isRestored()
            && fromExecutorReady && this.run.id > 0;
    }

    /**
     * 前の判定足の期限切れを保存し、現在足を評価する。通貨強弱待ちの区別はM5のみ。
     */
    void evaluateCurrentBar(const double fromBufferPips) {
        if (this.config.protectionOnly) {
            return;
        }

        datetime barTime = iTime(this.config.symbolName, this.timeFrame, 0);
        if (barTime <= 0) {
            return;
        }

        datetime expiredBar = this.entryController.observe(barTime);
        if (expiredBar > 0) {
            DecisionType unavailable;
            EaDecisionMapper::initialize(unavailable, expiredBar, this.run.id, this.config);
            unavailable.reasonCode = "ANALYSIS_UNAVAILABLE";
            if (this.timeFrame == PERIOD_M5
                    && this.entryController.hasAnalysisError(expiredBar, "CURRENCY_STRENGTH_WAITING")) {
                unavailable.reasonCode = "CURRENCY_STRENGTH_WAIT_EXPIRED";
            }

            this.enqueueDecision(unavailable, "");
            this.flushDecisions();
        }

        bool waiting;
        this.evaluateBar(barTime, fromBufferPips, waiting);
        if (waiting) {
            this.logAnalysisWait(barTime);
        }
    }

    /**
     * 時間足固有の準備状態と期限切れ条件で判定する。
     */
    virtual void evaluateEntry() = 0;

    /**
     * 時間足ごとの待機ログを出力する。
     */
    virtual void logAnalysisWait(const datetime fromBar) = 0;

    /** 親Timerによる保護処理の許可。 */
    bool scheduledProtection;

    /** 親Timerによる新規判定の許可。 */
    bool scheduledEntry;

    /** 全通貨巡回での次の判定可能時刻。 */
    ulong nextScheduledCheck;

    /** 再初期化による保存先の取り違えを防ぐ。 */
    bool initializationAttempted;

    /** 設定と排他取得が完了した場合true。 */
    bool started;

    /** LIVEの次回Entry評価時刻。 */
    ulong nextEntryTick;

    /** 判定バーごとのトレイル制御。 */
    EaTrailController<SnapshotType> trailController;

    /** 売買開始前に履歴を確認したバー。 */
    datetime lastWarmupBar;
};

#endif
