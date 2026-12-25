//+------------------------------------------------------------------+
//|                                               H1EaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_CONTROLLER_MQH
#define MSTNGH1EA_CONTROLLER_MQH

#include <Mstng\Database\Service\H1EaPersistenceService.mqh>
#include <MstngEaCommon\Runtime\EaRunMapper.mqh>
#include <MstngH1Ea\Config\H1EaConfig.mqh>
#include <MstngH1Ea\Runtime\H1EaClock.mqh>
#include <MstngH1Ea\Runtime\H1EaEntryController.mqh>
#include <MstngH1Ea\Runtime\H1EaEntryState.mqh>
#include <MstngH1Ea\Runtime\H1EaEventTimer.mqh>
#include <MstngH1Ea\Runtime\H1EaInstanceLock.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorStateBuilder.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Runtime\H1EaPreparationState.mqh>
#include <MstngH1Ea\Runtime\H1EaRestorationState.mqh>
#include <MstngH1Ea\Runtime\H1EaWarmupController.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategy.mqh>
#include <MstngH1Ea\Trade\H1EaTradeExecutor.mqh>

/**
 * 既存H1戦略の評価周期と、独立したZigZag保護SL管理を調停する。
 * 単一通貨イベント入口はLIVEのTimer EntryとTick保護を維持する。
 * 通貨別処理の入口はTimerを操作せず、外部スケジュールからも呼び出せる。
 */
class H1EaController : public H1EaEntryController {
public:
    /**
     * broker送信権限のない未初期化状態を作る。
     */
    H1EaController() {
        this.analysisCount = 0;
        this.lastAnalysisMicros = 0;
        this.maxAnalysisMicros = 0;
        this.analysisFinishedMicros = 0;
        this.started = false;
        this.persistencePreparation = false;
        this.preparationBeforeTradeStart = false;
        this.protectionEnabled = false;
        this.entryEnabled = false;
        this.nextScheduledEntryTick = 0;
        this.entryQueuedBar = 0;
        this.entryQueuedTick = 0;
        this.protectionAnalysisBar = 0;
        this.nextProtectionAnalysisTick = 0;
        this.restoredDecisionBar = 0;
        this.restoredBlockedBar = 0;
        this.restorationError = "";
        this.databaseReady = false;
        this.countsRestored = false;
        this.executorInitialized = false;
        this.auditStateLost = false;
        this.leaseLost = false;
        this.scheduledTickWarmup = false;
        this.nextMaintenanceTick = 0;
        this.nextEntryTick = 0;
        this.lockAcquiredAt = 0;
        this.lastTrailObservedBar = 0;
        this.lastWarmupBar = 0;
        this.testerWarmupActive = false;
        this.lastPreparationLogStatus = "";
        this.lastPreparationLogReason = "";
        this.lastPreparationLogMissingMask = 0;
        this.lastPreparationLogUnsynchronizedMask = 0;
        this.lastPreparationLogTime = 0;
    }

    /**
     * 単一通貨・全通貨ともにRun生成と分析準備より先に判定設定を固定する。
     */
    void setIndicatorSettings(const EaIndicatorSettings &fromSettings) {
        this.config.indicator = fromSettings;
        this.strategy.setIndicatorSettings(fromSettings);
    }

    /**
     * 設定と排他Lockを取得してRunを復元する。ここでは発注しない。
     */
    bool initialize(const string fromSymbol, const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime = 0) {
        if (this.preparationState.registered) {
            return false;
        }

        if (!this.config.initialize(fromSymbol, fromLotSize, fromMaxInitialStopLossPips,
                fromTesterTradeStartTime)) {
            this.logger.error("H1EaController.initialize", this.config.lastError);
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);
        if (!this.strategy.initialize(this.config.symbolName)) {
            this.logger.error("H1EaController.initialize", this.strategy.getLastError());
            return false;
        }

        if (!this.instanceLock.acquire(this.config.lockScope)) {
            this.logger.error("H1EaController.initialize", "INSTANCE_ALREADY_LOCKED");
            this.strategy.destroy();
            return false;
        }

        this.lockAcquiredAt = TimeLocal();
        this.initializeRun();
        if (StringLen(this.run.configHash) != 64 || StringLen(this.run.analysisInputHash) != 64) {
            this.logger.error("H1EaController.initialize", "CONFIG_HASH_UNAVAILABLE");
            this.strategy.destroy();
            this.instanceLock.release();
            return false;
        }

        this.started = true;
        this.lastTrailObservedBar = iTime(this.config.symbolName, PERIOD_H1, 0);
        this.nextEntryTick = GetTickCount64() + 1000;

        if (!this.connectAndRestore()) {
            this.logger.error("H1EaController.initialize", "DB制限状態: " + this.persistence.getLastError());
        }
        if (this.leaseLost) {
            this.shutdown(REASON_INITFAILED);
            return false;
        }

        this.nextMaintenanceTick = H1EaClock::milliseconds() + 5000;
        this.logger.info("H1EaController.initialize", "START " + this.config.contextKey
            + " DB=" + this.config.databaseFileName + " " + this.config.createCanonicalText());

        return true;
    }

    /**
     * 外部巡回用に通貨だけを登録する。DB・Lock・取引機能は初期化しない。
     * 分析リソースの作成は最初の巡回に委ね、28通貨の同期作業をOnInitへ集中させない。
     *
     * @param fromSymbol 事前確認済みのbrokerシンボル名。
     * @return 他の起動経路を使用しておらず、登録できた場合true。
     */
    bool initializePreparation(const string fromSymbol) {
        if (this.started || this.preparationState.registered || fromSymbol == "") {
            return false;
        }

        this.preparationState.reset();
        this.preparationBeforeTradeStart = false;
        this.preparationState.symbolName = fromSymbol;
        this.lastPreparationLogStatus = "";
        this.lastPreparationLogReason = "";
        this.lastPreparationLogMissingMask = 0;
        this.lastPreparationLogUnsynchronizedMask = 0;
        this.lastPreparationLogTime = 0;
        this.preparationState.registered = true;
        this.preparationState.status = "REGISTERED";

        return true;
    }

    /**
     * 複数通貨準備用の設定とLockを確保する。DB接続は親のschema確認後に行う。
     */
    bool initializePersistencePreparation(const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime,
            const string fromSessionUid) {
        if (!this.preparationState.registered || this.started || this.persistencePreparation) {
            return false;
        }

        this.persistencePreparation = true;
        if (!this.config.initialize(this.preparationState.symbolName, fromLotSize,
                fromMaxInitialStopLossPips, fromTesterTradeStartTime, fromSessionUid)) {
            this.restorationError = this.config.lastError;
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);
        if (!this.instanceLock.acquire(this.config.lockScope)) {
            this.restorationError = "INSTANCE_ALREADY_LOCKED";
            return false;
        }

        this.initializeRun();
        this.run.programVersion = "1.11";
        if (!H1EaSql::isHash(this.run.configHash) || !H1EaSql::isHash(this.run.analysisInputHash)) {
            this.restorationError = "CONFIG_HASH_UNAVAILABLE";
            return false;
        }

        return true;
    }

    /**
     * 親が準備したDBへRunを登録する。初回DB復元失敗は全体の起動失敗とする。
     * H1履歴の未取得だけでは起動を拒否しない。
     */
    bool startPersistencePreparation() {
        if (!this.persistencePreparation || this.started || !this.instanceLock.isHeld()) {
            return false;
        }

        this.lockAcquiredAt = TimeLocal();
        this.started = true;
        if (!this.connectAndRestore()) {
            this.restorationError = this.persistence.getLastError();
            return false;
        }

        this.nextMaintenanceTick = H1EaClock::milliseconds() + 5000;
        this.logger.info(__FUNCTION__, "DB_PREPARATION session=" + this.run.sessionUid
            + " context=" + this.config.contextKey + " entry=disabled protection=waiting");

        return true;
    }

    /**
     * 全通貨の起動成功後、親だけが保護処理の接続可否を確認する。
     */
    bool canEnableProtection() {
        return this.started && this.persistencePreparation && this.databaseReady
            && this.countsRestored && this.executorInitialized && !this.leaseLost
            && !this.scheduledTickWarmup && this.instanceLock.isHeld()
            && this.run.id > 0 && this.run.leaseExpiresAt > TimeLocal();
    }

    /**
     * 保護処理だけを有効にする。OnInitでは照合・注文・SL変更を行わない。
     */
    void enableProtection() {
        this.protectionEnabled = true;
        this.executor.setRequireCurrentQuote(true);
        this.lastTrailObservedBar = iTime(this.config.symbolName, PERIOD_H1, 0);
    }

    /**
     * 全通貨の起動確認と親Timer開始後、新規判定の巡回を接続する。ここでは発注しない。
     */
    void enableEntry() {
        if (!this.protectionEnabled) {
            return;
        }

        this.entryEnabled = true;
        this.nextScheduledEntryTick = H1EaClock::milliseconds() + 1000;
    }

    /**
     * 現在バーの未判定Entryを親へ渡す。保有やSpreadによる見送りはJudge後に行う。
     * 初めて巡回対象となった時刻を保持し、分析までの待ち時間を記録する。
     */
    datetime getPendingEntryBar() {
        if (!this.started || !this.persistencePreparation || !this.entryEnabled
                || !this.protectionEnabled || !this.countsRestored || !this.executorInitialized
                || this.scheduledTickWarmup || this.run.id <= 0 || this.leaseLost
                || this.run.leaseExpiresAt <= TimeLocal()
                || this.config.isBeforeTesterTradeStart(TimeCurrent())
                || H1EaClock::milliseconds() < this.nextScheduledEntryTick) {
            return 0;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        if (barTime <= 0 || this.entryState.isFinalized(barTime)) {
            return 0;
        }

        if (this.entryQueuedBar != barTime) {
            this.entryQueuedBar = barTime;
            this.entryQueuedTick = H1EaClock::milliseconds();
        }

        return barTime;
    }

    /**
     * 履歴・DB判定復元・自通貨の気配を確認し、共通のJudgeと発注処理へ進める。
     * LIVE再試行は30秒、Testerはテスト内1秒以上空ける。過去バーは発注しない。
     */
    void processScheduledEntry(const datetime fromBarTime, const bool fromNormalTimerReady) {
        if (!fromNormalTimerReady || fromBarTime <= 0 || fromBarTime != this.getPendingEntryBar()) {
            return;
        }

        ulong startedTick = H1EaClock::milliseconds();
        ulong queueWaitMilliseconds = startedTick - this.entryQueuedTick;
        this.entryQueuedBar = 0;
        this.nextScheduledEntryTick = startedTick + 30000;
        if (this.config.isTester) {
            this.nextScheduledEntryTick = startedTick + 1000;
        }

        if (!this.preparationState.resourcesInitialized || !this.preparationState.historyReady
                || this.preparationState.h1BarTime != fromBarTime || this.restoredDecisionBar != fromBarTime
                || !this.executor.hasCurrentEntryQuote(fromBarTime)) {
            return;
        }

        this.logger.info(__FUNCTION__, "SCHEDULE_ENTRY H1=" + IntegerToString(fromBarTime)
            + " queueWaitMs=" + H1EaTextUtil::ticket(queueWaitMilliseconds)
            + " barDelaySeconds=" + IntegerToString(TimeCurrent() - fromBarTime));
        this.evaluateEntry(fromNormalTimerReady);
        this.logger.info(__FUNCTION__, "SCHEDULE_ENTRY_END H1=" + IntegerToString(fromBarTime)
            + " elapsedMs=" + H1EaTextUtil::ticket(H1EaClock::milliseconds() - startedTick));
    }

    /**
     * 親のTick振分けと通知補完に使う登録済み通貨を返す。
     */
    string getSymbolName() { return this.preparationState.symbolName; }

    /**
     * 親の優先巡回へ、現在バーの未処理トレイルを渡す。古いバーは持ち越さない。
     */
    datetime getPendingTrailBar() {
        if (!this.started || !this.protectionEnabled || !this.executorInitialized
                || this.scheduledTickWarmup || this.leaseLost || this.run.leaseExpiresAt <= TimeLocal()) {
            return 0;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        if (barTime <= 0 || barTime == this.lastTrailObservedBar || !this.executor.isTrailEligible(barTime)) {
            return 0;
        }

        if (barTime == this.protectionAnalysisBar && H1EaClock::milliseconds() < this.nextProtectionAnalysisTick) {
            return 0;
        }

        return barTime;
    }

    /**
     * 履歴準備後に1通貨だけトレイルを分析する。履歴待ちは30秒以上空けて再巡回する。
     */
    void processScheduledTrail(const datetime fromBarTime) {
        if (fromBarTime <= 0 || fromBarTime != this.getPendingTrailBar()) {
            return;
        }

        this.protectionAnalysisBar = fromBarTime;
        this.nextProtectionAnalysisTick = H1EaClock::milliseconds() + 30000;

        if (!this.preparationState.resourcesInitialized || !this.preparationState.historyReady) {
            return;
        }

        this.processTrail(fromBarTime);
    }

    /**
     * 銘柄省略通知をこの通貨の保存済み識別子へ照合する。
     */
    bool matchesTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        return this.started && this.protectionEnabled && this.executorInitialized
            && this.executor.matchesTradeTransaction(fromTransaction, fromRequest, fromResult);
    }

    /**
     * 親が特定した通知を軽量受付する。重い照合は次のTimer/Tickへ委ねる。
     */
    void queueTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (!this.started || !this.protectionEnabled || !this.executorInitialized) {
            return;
        }

        MqlTradeTransaction transaction = fromTransaction;
        if (transaction.type != TRADE_TRANSACTION_REQUEST && transaction.symbol == "") {
            transaction.symbol = this.config.symbolName;
        }

        this.executor.observeTradeTransaction(transaction, fromRequest, fromResult);
    }

    /**
     * 帰属不明の通知は全通貨の照合予約だけに変換する。
     */
    void requestTradeReconciliation() {
        if (this.started && this.protectionEnabled && this.executorInitialized) {
            this.executor.requestReconciliation();
        }
    }

    /**
     * 全通貨分を毎Timer確認する軽量DB保守。履歴・broker照合・発注を呼ばない。
     */
    void processPersistencePreparation(const bool fromFastWarmup = false) {
        if (!this.started || !this.persistencePreparation) {
            return;
        }

        if (this.scheduledTickWarmup && !this.endScheduledTickWarmup()) {
            return;
        }

        if (fromFastWarmup && this.canUseScheduledFastTesterWarmup()) {
            this.maintainFastTesterWarmup();
            return;
        }

        this.maintainPersistence();
    }

    /**
     * 全通貨版の高速Tester準備可否をメモリで確認する。口座全体の注文数は親が確認する。
     * 照合済みの空状態だけを許可し、履歴の準備完了とは区別する。
     */
    bool canUseScheduledFastTesterWarmup() {
        if (!this.started || !this.persistencePreparation || !this.protectionEnabled || !this.entryEnabled
                || !this.hasWarmupResources()
                || this.preparationState.status == "ERROR"
                || ArraySize(this.decisionQueue) > 0) {
            return false;
        }

        return this.executor.isIdleForTesterWarmup(this.scheduledTickWarmup);
    }

    /**
     * 空の全通貨Tester Runを予約し、親のTimer停止前にbroker権限を止める。
     */
    bool beginScheduledTickWarmup() {
        if (this.scheduledTickWarmup) {
            return this.canUseScheduledFastTesterWarmup();
        }

        if (!this.config.isTester || !this.persistencePreparation || this.run.sessionUid == ""
                || !this.canUseScheduledFastTesterWarmup()) {
            return false;
        }

        if (!H1EaWarmupController::begin(this.persistence, this.run, this.scheduledTickWarmup)) {
            this.databaseReady = false;
            this.executor.setManagementAuthority(this.instanceLock.isHeld(), 0);
            this.logger.error(__FUNCTION__, this.persistence.getLastError());
            return false;
        }

        this.updateManagementAuthority();

        return true;
    }

    /**
     * 毎時のTickから予約だけを維持する。通常heartbeatや売買照合は行わない。
     */
    bool maintainScheduledTickWarmup() {
        if (!this.scheduledTickWarmup || !this.canUseScheduledFastTesterWarmup()) {
            return false;
        }

        bool refreshed = false;
        if (!H1EaWarmupController::maintain(this.persistence, this.run, refreshed)) {
            this.databaseReady = false;
            this.updateManagementAuthority();
            this.logger.error(__FUNCTION__, this.persistence.getLastError());
            return false;
        }

        if (refreshed) {
            this.updateManagementAuthority();
        }

        return true;
    }

    /**
     * 予約を通常60秒Leaseへ戻せた通貨だけbroker権限を復帰する。
     * DB失敗中も予約フラグを保持し、親の通常Timerから再試行する。
     */
    bool endScheduledTickWarmup() {
        if (!this.scheduledTickWarmup) {
            return true;
        }

        if (!this.started || !this.persistencePreparation || !this.config.isTester
                || this.leaseLost || !this.instanceLock.isHeld()) {
            this.updateManagementAuthority();
            return false;
        }

        if (!H1EaWarmupController::end(this.persistence, this.run, this.config.databaseFileName,
                this.databaseReady, this.scheduledTickWarmup)) {
            this.databaseReady = false;
            this.updateManagementAuthority();
            this.logger.error(__FUNCTION__, this.persistence.getLastError());
            return false;
        }

        this.databaseReady = true;
        this.nextMaintenanceTick = 0;
        this.updateManagementAuthority();

        return true;
    }

    /**
     * Tick起点の準備予約が未解除か返す。解除のDB失敗中もtrueを維持する。
     */
    bool isScheduledTickWarmup() const {
        return this.scheduledTickWarmup;
    }

    /**
     * 通常周期へ戻る際、高速期間のDB保守待ちを持ち越さない。
     */
    void resetScheduledMaintenance() {
        if (this.persistencePreparation) {
            this.nextMaintenanceTick = 0;
        }
    }

    /**
     * 履歴巡回で取得できた現在バーの判定済み状態を復元する。
     * DB照会の失敗や途中のバー切替は次の巡回で再試行する。
     */
    void restorePreparedDecision() {
        if (!this.started || !this.persistencePreparation || !this.databaseReady || this.leaseLost) {
            return;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        if (barTime <= 0 || barTime == this.restoredDecisionBar) {
            return;
        }

        H1EaDecisionEntity savedDecision;
        bool found = false;
        if (!this.persistence.loadDecision(this.config.contextKey, barTime, savedDecision, found)) {
            this.databaseReady = false;
            return;
        }

        if (barTime != iTime(this.config.symbolName, PERIOD_H1, 0)) {
            return;
        }

        if (found) {
            this.entryState.finalize(barTime);
        }
        this.restoredDecisionBar = barTime;
    }

    /**
     * DB復元結果をコピーする。DB復元完了はbroker照合完了を意味しない。
     */
    void getRestorationState(H1EaRestorationState &fromState) {
        fromState.reset();
        fromState.run = this.run;
        fromState.databaseReady = this.databaseReady;
        fromState.protectionEnabled = this.protectionEnabled && !this.scheduledTickWarmup;
        fromState.entryEnabled = this.entryEnabled && !this.scheduledTickWarmup;
        fromState.countsRestored = this.countsRestored;
        fromState.tradeRestored = this.executor.getRestoredTrade(fromState.trade, fromState.hasActiveTrade);
        fromState.decisionBar = this.restoredDecisionBar;
        fromState.blockedEntryBar = this.restoredBlockedBar;
        fromState.reason = this.restorationError;

        if (this.leaseLost) {
            fromState.status = "LEASE_LOST";
        } else if (!this.databaseReady) {
            fromState.status = "WAIT_DB";
            if (fromState.reason == "") {
                fromState.reason = this.persistence.getLastError();
            }
        } else if (this.auditStateLost) {
            fromState.status = "AUDIT_STATE_LOST";
        } else if (this.restoredDecisionBar <= 0) {
            fromState.status = "WAIT_H1";
        } else {
            fromState.status = "DB_RESTORED";
        }
    }

    /**
     * 表示専用にメモリの状態をコピーする。DB照会・価格取得・判定は実行しない。
     */
    void getMonitorState(H1EaMonitorSymbolState &fromState, const bool fromBeforeTradeStart,
            const bool fromTimerReady, const datetime fromCurrentBar) {
        fromState.reset();
        fromState.symbolName = this.preparationState.symbolName;
        fromState.historyReady = this.strategy.isHistoryPrepared();
        fromState.runId = this.run.id;
        fromState.leaseExpiresAt = (datetime)this.run.leaseExpiresAt;
        fromState.finalizedBar = this.entryState.getFinalizedBar();
        fromState.digits = this.config.digits;
        fromState.analysisCount = this.analysisCount;
        fromState.lastAnalysisMicros = this.lastAnalysisMicros;
        fromState.maxAnalysisMicros = this.maxAnalysisMicros;
        fromState.analysisFinishedMicros = this.analysisFinishedMicros;
        H1EaTradeEntity trade;
        fromState.tradeKnown = this.executor.getRestoredTrade(trade, fromState.activeTrade);
        H1EaMonitorStateBuilder::applyTrade(fromState, trade);

        if (!H1EaMonitorStateBuilder::applyAvailability(fromState,
                this.started && this.entryEnabled && this.protectionEnabled,
                this.leaseLost || this.run.leaseExpiresAt <= TimeLocal(), this.instanceLock.isHeld(),
                this.auditStateLost, this.databaseReady && this.countsRestored && this.executorInitialized,
                this.persistence.getLastError(), ArraySize(this.decisionQueue) > 0 || this.executor.hasUnsavedEvents())) {
            return;
        }

        H1EaMonitorStateBuilder::applyReadiness(fromState, this.preparationState, this.scheduledTickWarmup,
            fromBeforeTradeStart, fromTimerReady, fromCurrentBar, this.restoredDecisionBar, this.analysisRetry.getMessage());
    }

    /**
     * この通貨の履歴を準備する。波動分析・Judge・SignalCountの更新は行わない。
     * 準備済みの同一H1は省略する。売買開始到達時は同じH1でも再確認する。
     */
    void processPreparation() {
        if ((this.started && !this.persistencePreparation) || !this.preparationState.registered) {
            return;
        }

        datetime barTime = iTime(this.preparationState.symbolName, PERIOD_H1, 0);
        bool beforeTradeStart = this.config.isBeforeTesterTradeStart(TimeCurrent());
        if (this.preparationState.historyReady && this.strategy.isHistoryPrepared() && barTime > 0
                && barTime == this.preparationState.h1BarTime
                && beforeTradeStart == this.preparationBeforeTradeStart) {
            return;
        }

        this.preparationBeforeTradeStart = beforeTradeStart;
        this.preparationState.historyReady = false;
        this.preparationState.h1BarTime = barTime;

        if (!this.preparationState.resourcesInitialized) {
            if (!this.strategy.initialize(this.preparationState.symbolName)) {
                this.preparationState.status = "ERROR";
                this.preparationState.reason = this.strategy.getLastError();
                this.logPreparationHistory();
                return;
            }

            this.preparationState.resourcesInitialized = true;
        }

        if (!this.strategy.prepareHistory(this.config.testerTradeStartTime)) {
            this.preparationState.status = "WAIT_HISTORY";
            this.preparationState.reason = this.strategy.getLastError();
            this.logPreparationHistory();
            return;
        }

        if (barTime <= 0 || barTime != iTime(this.preparationState.symbolName, PERIOD_H1, 0)) {
            this.preparationState.status = "WAIT_HISTORY";
            this.preparationState.reason = "H1_BAR_UNAVAILABLE_OR_CHANGED";
            this.logPreparationHistory();
            return;
        }

        this.preparationState.historyReady = true;
        this.preparationState.status = "READY";
        this.preparationState.reason = "";
        this.logPreparationHistory();
    }

    /**
     * 読み取り用の準備状態コピーを返す。呼び出し元から内部状態を変更できない。
     * 履歴項目は最後の実確認結果を返し、市場参照・内部の売買ゲート更新は行わない。
     */
    void getPreparationState(H1EaPreparationState &fromState) {
        fromState = this.preparationState;
        fromState.historyChecked = this.strategy.isHistoryChecked();
        fromState.historyReady = this.strategy.isHistoryPrepared();
        fromState.historyMissingMask = this.strategy.getHistoryMissingMask();
        fromState.historyUnsynchronizedMask = this.strategy.getHistoryUnsynchronizedMask();
    }

    /**
     * 起動時の状態に合わせてイベントタイマーを開始する。
     */
    bool startTimer() {
        if (!this.started || this.persistencePreparation) {
            return false;
        }

        return this.updateEventTimer(this.canUseFastTesterWarmup());
    }

    /**
     * Tick側で照合・SL管理を行い、TesterだけEntryを評価する。
     * リスクのないTester準備中は履歴確認と低頻度のLease維持だけを行う。
     */
    void onTick() {
        if (!this.started || this.persistencePreparation) {
            return;
        }

        if (this.continueFastWarmup()) {
            this.processWarmup();
            return;
        }

        this.processMaintenance();

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        this.processProtection(barTime);
        this.processTrail(barTime);

        if (this.config.isTester) {
            this.processEntry(this.eventTimer.isNormalReady());
        }
    }

    /**
     * 通常1秒、リスクのないTester準備中は30秒TimerでLeaseを維持する。
     * LIVEの初回1秒・以降30秒評価は変更しない。
     */
    void onTimer() {
        if (!this.started || this.persistencePreparation) {
            return;
        }

        if (this.continueFastWarmup()) {
            return;
        }

        this.processMaintenance();
        this.processTradeReconciliation();

        if (!this.config.isTester && GetTickCount64() >= this.nextEntryTick) {
            this.nextEntryTick = GetTickCount64() + 30000;
            this.processEntry(this.eventTimer.isNormalReady());
        }
    }

    /**
     * 通貨単位のDB・Lease保守を実行する。Timerは変更しない。
     *
     * @param fromFastWarmup 高速保守を希望する場合true。安全条件を再確認する。
     */
    void processMaintenance(const bool fromFastWarmup = false) {
        if (!this.started || this.persistencePreparation) {
            return;
        }

        if (fromFastWarmup && this.canUseFastTesterWarmup()) {
            this.maintainFastTesterWarmup();
            return;
        }

        this.maintainPersistence();
    }

    /**
     * 通貨単位の管理権限を更新し、brokerの取引状態を照合する。
     */
    void processTradeReconciliation() {
        if (!this.started || this.scheduledTickWarmup
                || (this.persistencePreparation && !this.protectionEnabled) || !this.executorInitialized) {
            return;
        }

        this.updateManagementAuthority();
        this.executor.reconcile();
    }

    /**
     * 通貨単位の照合と保護SL・候補跨ぎ処理を実行する。波動分析は行わない。
     *
     * @param fromBarTime この通貨で取得した現在H1バー。取得不能時は0。
     */
    void processProtection(const datetime fromBarTime) {
        if (!this.started || this.scheduledTickWarmup
                || (this.persistencePreparation && !this.protectionEnabled) || !this.executorInitialized) {
            return;
        }

        this.processTradeReconciliation();
        this.executor.processPending(fromBarTime);
    }

    /**
     * 通貨単位のH1新規バーでトレイルを評価する。Entry状態は変更しない。
     *
     * @param fromBarTime 保護処理と共通の、この通貨の現在H1バー。
     */
    void processTrail(const datetime fromBarTime) {
        if (!this.started || this.scheduledTickWarmup
                || (this.persistencePreparation && !this.protectionEnabled) || !this.executorInitialized) {
            return;
        }

        if (fromBarTime > 0 && fromBarTime != this.lastTrailObservedBar) {
            this.lastTrailObservedBar = fromBarTime;
            if (this.executor.isTrailEligible(fromBarTime)) {
                H1EaStrategySnapshot trailSnapshot;
                ulong analysisStarted = GetMicrosecondCount();
                if (this.strategy.analyzeForTrail(trailSnapshot)) {
                    this.recordAnalysisDuration(analysisStarted);
                    if (this.persistencePreparation && (trailSnapshot.h1BarTime != fromBarTime
                            || iTime(this.config.symbolName, PERIOD_H1, 0) != fromBarTime)) {
                        return;
                    }

                    this.executor.evaluateTrail(fromBarTime, this.strategy.getWave());
                } else {
                    this.recordAnalysisDuration(analysisStarted);
                    this.executor.evaluateTrail(fromBarTime, NULL, this.strategy.getLastError());
                }

                this.executor.processPending(fromBarTime);
            }
        }
    }

    /**
     * 外部スケジュールから通貨単位のEntry評価を実行する。Timerは変更しない。
     *
     * @param fromNormalTimerReady 呼び出し元の通常Timer設定が成功済みの場合true。
     */
    void processEntry(const bool fromNormalTimerReady) {
        if (!this.started || this.persistencePreparation) {
            return;
        }

        this.evaluateEntry(fromNormalTimerReady);
    }

    /**
     * Tester売買開始前の履歴準備を実行する。Judge回数は消費しない。
     */
    void processWarmup() {
        if (!this.started || this.persistencePreparation || !this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            return;
        }

        this.processTesterWarmup();
    }

    /**
     * Tester売買開始前かつ、DB・排他・照合済み取引状態がすべて安全な場合だけ軽量化する。
     * ポジション・注文の総数は他銘柄も含め、存在時は保守的に通常管理へ戻す。
     */
    bool canUseFastTesterWarmup() {
        if (!this.started || this.persistencePreparation || !this.hasWarmupResources()
                || ArraySize(this.decisionQueue) > 0) {
            return false;
        }

        return this.executor.isIdleForTesterWarmup()
            && PositionsTotal() == 0 && OrdersTotal() == 0;
    }

    /**
     * broker通知は発注の戻り値より優先して履歴へ照合する。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (this.started && (!this.persistencePreparation || this.protectionEnabled) && this.executorInitialized) {
            this.executor.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 保存を試みてLeaseとLockを解放する。保有ポジションは閉じない。
     */
    void shutdown(const int fromReason) {
        this.entryEnabled = false;
        if (this.persistencePreparation && !this.protectionEnabled) {
            // 保護の有効化前に失敗した起動は、終了時もbroker照合を開始しない。
            string status = "STOPPED";
            string errorText = "";
            if (fromReason == REASON_INITFAILED) {
                status = "FAILED";
                errorText = "MULTI_SYMBOL_INITIALIZATION_FAILED";
            }

            if (this.run.id > 0 && !this.persistence.finishRun(this.run.id, status, errorText)) {
                this.logger.error(__FUNCTION__, "RUN_END_UNSAVED " + this.persistence.getLastError());
            }

            this.started = false;
            this.databaseReady = false;
            this.persistence.close();
            this.strategy.destroy();
            this.instanceLock.release();
            this.preparationBeforeTradeStart = false;
            this.preparationState.reset();
            this.persistencePreparation = false;
            return;
        }

        if (this.preparationState.registered && !this.protectionEnabled) {
            this.preparationBeforeTradeStart = false;
            this.strategy.destroy();
            this.preparationState.reset();
            return;
        }

        if (this.started) {
            this.finishPersistence(fromReason);
        }

        this.started = false;
        this.persistence.close();
        this.strategy.destroy();
        this.instanceLock.release();
        this.protectionEnabled = false;
        this.scheduledTickWarmup = false;
        this.persistencePreparation = false;
        this.preparationBeforeTradeStart = false;
        this.preparationState.reset();
    }

private:
    /** 履歴待ちのトレイル再巡回を制限する対象バー。 */
    datetime protectionAnalysisBar;

    /** 次に履歴待ちトレイルを再巡回できる時刻。 */
    ulong nextProtectionAnalysisTick;

    /** 外部巡回によるEntry再試行の最早時刻。 */
    ulong nextScheduledEntryTick;

    /** 親が最初に巡回対象として観測した未判定バー。 */
    datetime entryQueuedBar;

    /** 未判定バーを巡回対象として観測した時刻。 */
    ulong entryQueuedTick;

    /** DB準備初期化の拒否理由。 */
    string restorationError;

    /** 外部巡回用の通貨別履歴準備状態。 */
    H1EaPreparationState preparationState;

    /** 同一H1途中の売買開始到達でも履歴を再確認するための前回区分。 */
    bool preparationBeforeTradeStart;

    /** 初期化済み。 */
    bool started;

    /** LIVE Entryの次回評価時刻。 */
    ulong nextEntryTick;

    /** トレイル専用の観測バー。 */
    datetime lastTrailObservedBar;

    /** 全通貨Testerの履歴診断を最後に出した準備状態。分析待機状態とは共有しない。 */
    string lastPreparationLogStatus;

    /** 最後に出力した履歴準備の失敗理由。 */
    string lastPreparationLogReason;

    /** 最後に出力した不足足。本数・最古日時は比較対象に含めない。 */
    int lastPreparationLogMissingMask;

    /** 最後に出力した未同期足。不足足が同じ場合も同期変化は記録する。 */
    int lastPreparationLogUnsynchronizedMask;

    /** 最後に履歴診断を出力したTester内サーバー時刻。 */
    datetime lastPreparationLogTime;

    /** 単一通貨イベント入口のTimer管理。通貨別処理からは操作しない。 */
    H1EaEventTimer eventTimer;

    /**
     * 全通貨Testerの初回・状態/理由/不足足/同期変化だけを即時に記録する。
     * 不足足の診断を使用し、本数・最古日時だけの変化やREADY継続では再出力しない。
     * 同じ待機の日次集約は親に委ね、履歴取得・判定・分析待機状態は変更しない。
     */
    void logPreparationHistory() {
        if (!this.persistencePreparation || !this.config.isTester) {
            return;
        }

        string status = this.preparationState.status;
        string reason = this.preparationState.reason;
        int missingMask = this.strategy.getHistoryMissingMask();
        int unsynchronizedMask = this.strategy.getHistoryUnsynchronizedMask();
        datetime now = TimeCurrent();
        if (now >= this.lastPreparationLogTime && status == this.lastPreparationLogStatus
                && reason == this.lastPreparationLogReason
                && missingMask == this.lastPreparationLogMissingMask
                && unsynchronizedMask == this.lastPreparationLogUnsynchronizedMask) {
            return;
        }

        string historyText = this.strategy.getHistoryMissingStatusText();
        if (historyText == "") {
            historyText = "history=UNAVAILABLE";
            if (this.strategy.isHistoryPrepared()) {
                historyText = "history=READY";
            }
        }

        string message = "state=" + status + " reason=" + reason + " " + historyText;
        string logText = "PREPARATION_HISTORY symbol=" + this.preparationState.symbolName
            + " simulatedTime=" + TimeToString(now, TIME_DATE | TIME_SECONDS)
            + " H1=" + IntegerToString(this.preparationState.h1BarTime) + " " + message;
        if (status == "ERROR") {
            this.logger.error("H1EaController.logPreparationHistory", logText);
        } else {
            this.logger.info("H1EaController.logPreparationHistory", logText);
        }

        this.lastPreparationLogStatus = status;
        this.lastPreparationLogReason = reason;
        this.lastPreparationLogMissingMask = missingMask;
        this.lastPreparationLogUnsynchronizedMask = unsynchronizedMask;
        this.lastPreparationLogTime = now;
    }

    /**
     * 単独・全銘柄の双方で、開始前・復元済み・監査正常・有効な所有権を要求する。
     */
    bool hasWarmupResources() {
        if (!this.config.isBeforeTesterTradeStart(TimeCurrent())
                || !this.databaseReady || !this.countsRestored || !this.executorInitialized
                || this.auditStateLost || this.leaseLost || !this.instanceLock.isHeld()
                || this.run.id <= 0 || this.run.leaseExpiresAt <= TimeLocal()) {
            return false;
        }

        return true;
    }

    /**
     * 単一銘柄のTickとTimerで高速準備の継続可否を再確認する。
     * タイマーの変更失敗時や保守後に安全条件を失った場合は通常処理へ進む。
     */
    bool continueFastWarmup() {
        bool fastWarmup = this.canUseFastTesterWarmup();
        if (!this.updateEventTimer(fastWarmup)) {
            fastWarmup = false;
        }

        if (fastWarmup) {
            this.processMaintenance(true);
            if (this.canUseFastTesterWarmup()) {
                return true;
            }

            this.updateEventTimer(false);
        }

        return false;
    }

    /**
     * 準備中30秒・通常1秒へ切り替える。更新失敗を成功扱いせず新規Entryを保留する。
     * 既存ポジションのTick起点の保護はTimer復旧待ちでも止めない。
     */
    bool updateEventTimer(const bool fromFastWarmup) {
        bool resetMaintenance = false;
        bool updated = this.eventTimer.update(fromFastWarmup, this.logger, resetMaintenance);
        if (resetMaintenance) {
            // Timer設定失敗時も高速期間の保守待ちを解除する。
            this.nextMaintenanceTick = 0;
        }

        return updated;
    }

    /**
     * 空のTester準備期間だけ、DB更新とキュー確認を最短30秒間隔にまとめる。
     * Leaseの有効期限60秒や失効時の停止条件は緩和しない。
     */
    void maintainFastTesterWarmup() {
        if (TimeLocal() >= this.run.heartbeatAt + 30) {
            this.maintainPersistence(true);
        }
    }

    /**
     * 登録前Runの固定設定を作成する。
     */
    void initializeRun() {
        EaRunMapper::initialize(this.run, this.config,
            H1EaConfig::getProgramVersion(), H1EaConfig::getStrategyVersion());
        if (this.config.indicator.enabled) {
            this.run.strategyVersion = "H1_ZIGZAG_ELLIOT_SHARED_ENTRY_V1";
        }

        this.run.sessionUid = this.config.sessionUid;
    }
};

#endif
