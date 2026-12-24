//+------------------------------------------------------------------+
//|                                    H1EaMultiSymbolController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_MULTISYMBOLCONTROLLER_MQH
#define MSTNGH1EA_MULTISYMBOLCONTROLLER_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Runtime\EaMultiSymbolController.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>
#include <MstngH1Ea\H1EaController.mqh>
#include <MstngH1Ea\Runtime\H1EaEventTimer.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Runtime\H1EaPreparationState.mqh>

/**
 * 固定28通貨を通常はTimerで巡回し、Testerの空待機中はTickで毎時まとめて準備する。
 * 全通貨の保護を優先し、トレイルまたはEntryを1イベント1分析で巡回する。子Timerは開始しない。
 */
class H1EaMultiSymbolController : public EaMultiSymbolController<H1EaController, H1EaEventTimer, H1EaOperationLogger, H1EaMonitorState> {
public:
    /**
     * H1専用の予約・復元ログを初期化し、親に28通貨の管理を委ねる。
     */
    H1EaMultiSymbolController()
            : EaMultiSymbolController<H1EaController, H1EaEventTimer, H1EaOperationLogger, H1EaMonitorState>(PERIOD_H1, "H1") {
        this.warmupReservationsPending = false;
        for (int i = 0; i < ArraySize(this.lastRestorationStatus); i++) {
            this.lastRestorationStatus[i] = "";
        }
    }

    /**
     * 途中失敗を含め、自分が所有する資源だけを解放する。
     */
    ~H1EaMultiSymbolController() {
        this.shutdown(REASON_REMOVE);
    }

    /**
     * 共通リストと全銘柄を確認してから、通貨別Controllerを28個登録する。
     * 履歴取得と分析ハンドル作成はTimer巡回へ委ねる。
     */
    bool initialize(const double fromLotSize, const double fromMaxInitialStopLossPips,
            const datetime fromTesterTradeStartTime, EaSymbolRegistry *fromRegistry = NULL) {
        if (this.started) {
            return false;
        }

        this.lastError = "";
        this.sessionUid = "";
        this.testerTradeStartTime = fromTesterTradeStartTime;
        this.warmupReservationsPending = false;
        this.lastWarmupPreparationTime = 0;
        this.resetMonitorMetrics();

        EaSymbolRegistry localRegistry;
        EaSymbolRegistry *symbols = fromRegistry;
        if (symbols == NULL) {
            symbols = GetPointer(localRegistry);
        }

        string sourceMode = "LIVE";
        string databaseFileName = "mstng-h1-ea.sqlite";
        if (Util::isStrategyTester()) {
            sourceMode = "TESTER";
            databaseFileName = "mstng-h1-ea-tester.sqlite";
        }

        if (!this.prepareSymbols(symbols, sourceMode)) {
            return false;
        }

        for (int i = 0; i < symbols.size(); i++) {
            string symbol = symbols.nameAt(i);
            if (!this.registerSymbol(i, symbol)) {
                return false;
            }

            if (!this.controllers[i].initializePersistencePreparation(fromLotSize,
                    fromMaxInitialStopLossPips, fromTesterTradeStartTime, this.sessionUid)) {
                H1EaRestorationState state;
                this.controllers[i].getRestorationState(state);
                return this.fail("SYMBOL_CONFIGURATION_OR_LOCK_FAILED: " + symbol + " " + state.reason);
            }
        }

        if (!this.cleanupTesterWarmupReservations(databaseFileName)) {
            return this.fail("TESTER_WARMUP_CLEANUP_FAILED");
        }

        // 全Lock取得後、親だけがschema移行を行う。子は既存schemaへ接続するだけ。
        H1EaDatabaseContext database;
        if (!database.open(databaseFileName, true)) {
            return this.fail("DATABASE_SCHEMA_PREPARATION_FAILED");
        }

        database.close();

        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (!this.controllers[i].startPersistencePreparation()) {
                H1EaRestorationState state;
                this.controllers[i].getRestorationState(state);
                return this.fail("SYMBOL_RESTORE_FAILED: " + state.run.symbolName + " " + state.reason);
            }

            // 起動処理が長引いても、先に登録したRunのLeaseを失効させない。
            for (int j = 0; j <= i; j++) {
                this.controllers[j].processPersistencePreparation();
                H1EaRestorationState state;
                this.controllers[j].getRestorationState(state);
                if (!state.databaseReady || state.status == "LEASE_LOST") {
                    return this.fail("STARTUP_LEASE_OR_DATABASE_FAILED: " + state.run.symbolName);
                }
            }
        }

        this.scheduler.resetPreparation();
        this.timerLogger.initialize(_Symbol, 0, this.sessionUid);
        this.started = true;
        this.logger.info(__FUNCTION__, "MULTI_SYMBOL_ENTRY symbols=28 timeFrame=H1 entry=waiting session=" + this.sessionUid);

        return true;
    }

    /**
     * 指定通貨の準備状態をコピーする。無効な参照では未登録状態を返す。
     */
    virtual bool getPreparationState(const int fromIndex, H1EaPreparationState &fromState) {
        fromState.reset();
        if (!this.started || fromIndex < 0 || fromIndex >= ArraySize(this.controllers)) {
            return false;
        }

        this.controllers[fromIndex].getPreparationState(fromState);

        return true;
    }

    /**
     * 指定通貨のDB復元状態を返す。売買可能状態とは区別する。
     */
    bool getRestorationState(const int fromIndex, H1EaRestorationState &fromState) {
        fromState.reset();
        if (!this.started || fromIndex < 0 || fromIndex >= ArraySize(this.controllers)) {
            return false;
        }

        this.controllers[fromIndex].getRestorationState(fromState);

        return true;
    }

    /**
     * 表示・定期ログ用の状態を集計する。新しいDB照会・broker照合・分析は行わない。
     */
    virtual void getMonitorState(H1EaMonitorState &fromState) {
        fromState.reset();
        if (!this.started) {
            return;
        }

        fromState.sessionUid = this.sessionUid;
        if (Util::isStrategyTester()) {
            fromState.sourceMode = "TESTER";
        }
        fromState.serverTime = TimeCurrent();
        fromState.beforeTradeStart = this.isBeforeTesterTradeStart();
        fromState.fastWarmup = this.fastWarmupActive;
        fromState.timerSeconds = this.eventTimer.getSeconds();
        fromState.timerCount = this.timerCount;
        fromState.lastTimerMicros = this.lastTimerMicros;
        fromState.maxTimerMicros = this.maxTimerMicros;
        fromState.warmupCount = this.warmupCount;
        fromState.lastWarmupMicros = this.lastWarmupMicros;
        fromState.maxWarmupMicros = this.maxWarmupMicros;
        fromState.lastProtectionGapMs = this.lastProtectionGapMs;
        fromState.maxProtectionGapMs = this.maxProtectionGapMs;
        fromState.memoryMb = MQLInfoInteger(MQL_MEMORY_USED);

        datetime currentBar = (datetime)((long)fromState.serverTime / 3600 * 3600);
        ulong lastAnalysisFinished = 0;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            this.controllers[i].getMonitorState(fromState.symbols[i], fromState.beforeTradeStart,
                this.eventTimer.isNormalReady() || (fromState.beforeTradeStart
                    && fromState.fastWarmup && fromState.timerSeconds == 0), currentBar);
            fromState.symbolCount++;
            if (fromState.symbols[i].historyReady) {
                fromState.historyReadyCount++;
            }
            if (fromState.symbols[i].category == "STOPPED") {
                fromState.stoppedCount++;
            } else if (fromState.symbols[i].category == "PREPARING") {
                fromState.preparingCount++;
            } else {
                fromState.watchingCount++;
            }
            if (fromState.symbols[i].activeTrade) {
                fromState.activeTradeCount++;
            }
            fromState.analysisCount += fromState.symbols[i].analysisCount;
            if (fromState.symbols[i].maxAnalysisMicros > fromState.maxAnalysisMicros) {
                fromState.maxAnalysisMicros = fromState.symbols[i].maxAnalysisMicros;
            }
            if (fromState.symbols[i].analysisFinishedMicros > lastAnalysisFinished) {
                lastAnalysisFinished = fromState.symbols[i].analysisFinishedMicros;
                fromState.lastAnalysisMicros = fromState.symbols[i].lastAnalysisMicros;
            }
        }
    }

protected:
    /**
     * Tester内のサーバー日ごとに、取得済み履歴状態だけで28通貨の待機を1行に集約する。
     * 初回一括準備後、または通常巡回28イベント後に集計する。履歴取得や売買判定は行わない。
     */
    virtual void logHistoryWaitSummary() override {
        if (!Util::isStrategyTester() || (this.warmupCount == 0
                && this.timerCount < (ulong)this.getSymbolCount())) {
            return;
        }

        long currentDay = (long)TimeCurrent() / 86400;
        if (currentDay == this.lastHistorySummaryDay) {
            return;
        }

        this.lastHistorySummaryDay = currentDay;
        int readyCount = 0;
        int pendingCount = 0;
        int errorCount = 0;
        int missingCounts[5] = {0, 0, 0, 0, 0};
        for (int i = 0; i < this.getSymbolCount(); i++) {
            H1EaPreparationState state;
            this.getPreparationState(i, state);
            if (state.historyChecked && state.historyReady) {
                readyCount++;
            }
            if (!state.historyChecked) {
                pendingCount++;
            }
            if (state.status == "ERROR") {
                errorCount++;
            }
            for (int j = 0; j < ArraySize(missingCounts); j++) {
                if (state.historyChecked && (state.historyMissingMask & (1 << j)) != 0) {
                    missingCounts[j]++;
                }
            }
        }

        if (readyCount == this.getSymbolCount()) {
            return;
        }

        string message = "HISTORY_WAIT ready=" + IntegerToString(readyCount)
            + "/" + IntegerToString(this.getSymbolCount());
        string timeFrames[5] = {"MN1", "W1", "D1", "H4", "H1"};
        for (int i = 0; i < ArraySize(missingCounts); i++) {
            if (missingCounts[i] > 0) {
                message += " " + timeFrames[i] + "不足=" + IntegerToString(missingCounts[i]);
            }
        }

        if (pendingCount > 0) {
            message += " pending=" + IntegerToString(pendingCount);
        }
        if (errorCount > 0) {
            message += " error=" + IntegerToString(errorCount);
        }

        this.timerLogger.info(__FUNCTION__, message);
    }

    /**
     * H1未取得の銘柄もEntryと同じ巡回に含める。
     */
    virtual bool isPreparationPending(const int fromIndex) override {
        H1EaPreparationState state;
        this.controllers[fromIndex].getPreparationState(state);

        return !state.resourcesInitialized || state.h1BarTime <= 0;
    }

    /**
     * 選択した一銘柄を準備・復元し、トレイルとEntryの一方だけを処理する。
     */
    virtual void processScheduledCandidate(const EaScheduledCandidate &fromCandidate, const string fromMethod) override {
        int symbolIndex = fromCandidate.symbolIndex;
        int entrySymbolIndex = fromCandidate.entrySymbolIndex;
        datetime entryBarTime = fromCandidate.entryBarTime;
        datetime trailBarTime = fromCandidate.trailBarTime;
        ulong operationStartedMicros;
        H1EaPreparationState previousState;
        H1EaPreparationState currentState;
        this.controllers[symbolIndex].getPreparationState(previousState);
        operationStartedMicros = GetMicrosecondCount();
        this.controllers[symbolIndex].processPreparation();
        this.logSlowOperation(this.controllers[symbolIndex].getSymbolName(),
            "onTimer.processPreparation", operationStartedMicros);

        if (!this.isBeforeTesterTradeStart()) {
            operationStartedMicros = GetMicrosecondCount();
            this.controllers[symbolIndex].restorePreparedDecision();
            this.logSlowOperation(this.controllers[symbolIndex].getSymbolName(),
                "onTimer.restorePreparedDecision", operationStartedMicros);
        }

        if (trailBarTime > 0) {
            operationStartedMicros = GetMicrosecondCount();
            this.controllers[symbolIndex].processScheduledTrail(trailBarTime);
            this.logSlowOperation(this.controllers[symbolIndex].getSymbolName(),
                "onTimer.processScheduledTrail", operationStartedMicros);
        } else if (entrySymbolIndex == symbolIndex && entryBarTime > 0) {
            operationStartedMicros = GetMicrosecondCount();
            this.controllers[symbolIndex].processScheduledEntry(entryBarTime, this.eventTimer.isNormalReady());
            this.logSlowOperation(this.controllers[symbolIndex].getSymbolName(),
                "onTimer.processScheduledEntry", operationStartedMicros);
        }

        operationStartedMicros = GetMicrosecondCount();
        this.logRestorationState(symbolIndex);
        this.logSlowOperation(this.controllers[symbolIndex].getSymbolName(),
            "onTimer.logRestorationState", operationStartedMicros);
        this.controllers[symbolIndex].getPreparationState(currentState);
        if (!Util::isStrategyTester() && (previousState.status != currentState.status
                || previousState.reason != currentState.reason)) {
            this.logger.info(fromMethod, currentState.symbolName + " " + currentState.status
                + " H1=" + IntegerToString(currentState.h1BarTime) + " " + currentState.reason);
        }
    }

    /**
     * 全通貨の空状態を確認し、Tester開始前だけTimerを止めてTickで準備する。
     * 各Runの予約に成功してからTimerを停止し、通常処理への復帰は予約解除後に行う。
     */
    virtual bool processFastTesterWarmup() override {
        if (!this.canUseFastTesterWarmup()) {
            this.endFastTesterWarmup();
            return false;
        }

        if (!this.fastWarmupActive) {
            this.warmupReservationsPending = true;
            for (int i = 0; i < ArraySize(this.controllers); i++) {
                if (!this.controllers[i].beginScheduledTickWarmup()) {
                    this.endFastTesterWarmup();
                    return false;
                }
            }

            EventKillTimer();
            this.eventTimer.reset();
            this.fastWarmupActive = true;
            this.lastWarmupPreparationTime = 0;
            this.timerLogger.info(__FUNCTION__, "TESTER_TICK_WARMUP START symbols=28 interval=3600 timer=OFF");
        }

        if (!this.processWarmupPreparation() || !this.canUseFastTesterWarmup()) {
            this.endFastTesterWarmup();
            return false;
        }

        return true;
    }

    /**
     * 復元状態の変化だけを記録する。pending状態はDBからの読取値として扱う。
     */
    virtual void logRestorationState(const int fromIndex) override {
        H1EaRestorationState state;
        this.controllers[fromIndex].getRestorationState(state);
        string status = state.status + " " + state.reason;
        if (this.lastRestorationStatus[fromIndex] == status) {
            return;
        }

        this.lastRestorationStatus[fromIndex] = status;
        string message = state.run.symbolName + " " + status + " run=" + IntegerToString(state.run.id)
            + " trade=" + IntegerToString(state.trade.id) + " pending=" + state.trade.pendingStopLossKind;
        if (state.status == "LEASE_LOST" || state.status == "AUDIT_STATE_LOST") {
            this.logger.error(__FUNCTION__, message);
        } else {
            this.logger.info(__FUNCTION__, message);
        }
    }

private:
    /** 子に待機予約を設定済み、または予約解除の再試行が必要な場合true。 */
    bool warmupReservationsPending;

    /** 同一のDB待機ログを繰り返さないための通貨別状態。 */
    string lastRestorationStatus[28];

    /**
     * 全通貨の照合済み空状態と口座全体の無保有を確認してから高速化する。
     * 売買開始へ到達したイベントでは通常周期へ戻す。
     */
    bool canUseFastTesterWarmup() {
        if (!this.started || !this.timerStarted || !this.isBeforeTesterTradeStart()
                || PositionsTotal() != 0 || OrdersTotal() != 0) {
            return false;
        }

        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (!this.controllers[i].canUseScheduledFastTesterWarmup()) {
                return false;
            }
        }

        return true;
    }

    /**
     * 通常Timerを再開して全Runの予約解除を試みる。失敗した通貨は子側で操作を停止する。
     */
    void endFastTesterWarmup() {
        bool wasActive = this.fastWarmupActive;
        this.updateEventTimer(false);
        if (!wasActive && !this.warmupReservationsPending) {
            return;
        }

        bool restored = true;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (this.controllers[i].isScheduledTickWarmup()) {
                if (!this.controllers[i].endScheduledTickWarmup()) {
                    restored = false;
                }
                this.logRestorationState(i);
            }
        }

        this.warmupReservationsPending = !restored;
        this.fastWarmupActive = false;
        this.lastWarmupPreparationTime = 0;
        if (wasActive) {
            this.timerLogger.info(__FUNCTION__, "TESTER_TICK_WARMUP END timerSeconds=" + IntegerToString(this.eventTimer.getSeconds()));
        }
    }

    /**
     * 初回とテスト内1時間経過後のTickで、28通貨をまとめて準備する。
     * Tick欠落分を繰り返し処理せず現在時刻で1回だけ確認し、分析・Judge・発注は行わない。
     */
    bool processWarmupPreparation() {
        datetime now = TimeCurrent();
        if (this.lastWarmupPreparationTime > 0 && now >= this.lastWarmupPreparationTime
                && now - this.lastWarmupPreparationTime < 3600) {
            return true;
        }

        this.lastWarmupPreparationTime = now;
        ulong startedMicros = GetMicrosecondCount();
        bool prepared = true;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (!this.controllers[i].maintainScheduledTickWarmup()) {
                this.logRestorationState(i);
                prepared = false;
                break;
            }
            this.controllers[i].processPreparation();
        }

        this.recordWarmupDuration(startedMicros);

        return prepared;
    }

    /**
     * 全28通貨のOS Lock取得後に、同じ管理対象の異常終了したTester待機予約だけを整理する。
     * schema移行より先に実行し、LIVE・通常Lease・別口座・別Magicは変更しない。
     */
    bool cleanupTesterWarmupReservations(const string fromFileName) {
        if (!Util::isStrategyTester()) {
            return true;
        }

        SqliteDatabase database(fromFileName, true);
        if (!database.open()) {
            return false;
        }

        int handle = database.getHandle();
        long tableCount = 0;
        if (!H1EaSql::scalar(handle, "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='h1_ea_runs'", tableCount)) {
            return false;
        }

        if (tableCount == 0) {
            return true;
        }

        long sessionColumnCount = 0;
        if (!H1EaSql::scalar(handle, "SELECT COUNT(*) FROM pragma_table_info('h1_ea_runs') WHERE name='session_uid'", sessionColumnCount)) {
            return false;
        }

        if (sessionColumnCount == 0) {
            return true;
        }

        if (!H1EaSql::execute(handle, "PRAGMA busy_timeout=5000") || !H1EaSql::execute(handle, "BEGIN IMMEDIATE")) {
            return false;
        }

        bool success = true;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            H1EaRestorationState state;
            this.controllers[i].getRestorationState(state);
            string sql = "UPDATE h1_ea_runs SET status='INTERRUPTED',ended_at=heartbeat_at,lease_expires_at=heartbeat_at"
                + ",error_text=error_text||'|TESTER_WARMUP_ABANDONED' WHERE source_mode='TESTER' AND status='RUNNING'"
                + " AND lease_expires_at=" + IntegerToString((long)H1EaPersistenceService::getTesterWarmupLeaseExpiresAt())
                + " AND account_server=" + H1EaSql::text(state.run.accountServer)
                + " AND account_login=" + IntegerToString(state.run.accountLogin)
                + " AND symbol_name=" + H1EaSql::text(state.run.symbolName)
                + " AND time_frame=" + IntegerToString(PERIOD_H1)
                + " AND magic_number=" + H1EaSql::text(state.run.magicNumber)
                + " AND session_uid IS NOT NULL AND session_uid<>" + H1EaSql::text(this.sessionUid);
            if (!H1EaSql::execute(handle, sql)) {
                success = false;
                break;
            }
        }

        if (success && H1EaSql::execute(handle, "COMMIT")) {
            return true;
        }

        H1EaSql::execute(handle, "ROLLBACK");

        return false;
    }
};

#endif
