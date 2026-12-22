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
#include <MstngH1Ea\H1EaController.mqh>
#include <MstngH1Ea\Runtime\H1EaEventTimer.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Runtime\H1EaRuntimeMetrics.mqh>
#include <MstngH1Ea\Runtime\H1EaSymbolScheduler.mqh>
#include <MstngH1Ea\Runtime\H1EaTradeTransactionRouter.mqh>

/**
 * 固定28通貨を通常はTimerで巡回し、Testerの空待機中はTickで毎時まとめて準備する。
 * 全通貨の保護を優先し、トレイルまたはEntryを1イベント1分析で巡回する。子Timerは開始しない。
 */
class H1EaMultiSymbolController : public H1EaRuntimeMetrics {
public:
    /**
     * 子ControllerとTimerの所有状態を初期化する。
     */
    H1EaMultiSymbolController() {
        this.started = false;
        this.timerStarted = false;
        this.fastWarmupActive = false;
        this.warmupReservationsPending = false;
        this.lastWarmupPreparationTime = 0;
        this.resetMonitorMetrics();
        this.testerTradeStartTime = 0;
        this.scheduler.reset();
        this.chartSymbolIndex = -1;
        this.lastError = "";
        this.sessionUid = "";
        this.logger.setSymbolNameAndTimeFrame(_Symbol, PERIOD_H1);
        this.logger.setLevel(LOG_INFO);
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            this.controllers[i] = NULL;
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
            const datetime fromTesterTradeStartTime) {
        if (this.started) {
            return false;
        }

        this.lastError = "";
        this.sessionUid = "";
        this.testerTradeStartTime = fromTesterTradeStartTime;
        this.warmupReservationsPending = false;
        this.lastWarmupPreparationTime = 0;
        this.resetMonitorMetrics();

        if (_Period != PERIOD_H1) {
            return this.fail("H1_CHART_REQUIRED");
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            return this.fail("OPTIMIZATION_NOT_SUPPORTED");
        }

        SymbolNameInfoAll symbols;
        symbols.setAll();
        if (symbols.size() != ArraySize(this.controllers)) {
            return this.fail("SYMBOL_COUNT_MISMATCH");
        }

        for (int i = 0; i < symbols.size(); i++) {
            SymbolNameInfo *symbol = symbols.getSymbolNameInfo(i);
            if (symbol == NULL || symbol.symbolName == "" || !symbol.isTarget) {
                return this.fail("INVALID_SYMBOL_LIST");
            }

            for (int j = 0; j < i; j++) {
                SymbolNameInfo *previousSymbol = symbols.getSymbolNameInfo(j);
                if (previousSymbol.symbolName == symbol.symbolName) {
                    return this.fail("DUPLICATE_SYMBOL: " + symbol.symbolName);
                }
            }

            if (!SymbolSelect(symbol.symbolName, true)) {
                return this.fail("SYMBOL_UNAVAILABLE: " + symbol.symbolName);
            }
        }

        string sourceMode = "LIVE";
        string databaseFileName = "mstng-h1-ea.sqlite";
        if (Util::isStrategyTester()) {
            sourceMode = "TESTER";
            databaseFileName = "mstng-h1-ea-tester.sqlite";
        }

        this.sessionUid = H1EaTextUtil::hash("H1_EA_SESSION_V1|" + sourceMode + "|"
            + AccountInfoString(ACCOUNT_SERVER) + "|" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
            + "|" + IntegerToString(ChartID()) + "|" + IntegerToString(TimeLocal())
            + "|" + H1EaTextUtil::ticket(GetTickCount64()) + "|" + H1EaTextUtil::ticket(GetMicrosecondCount()));
        if (!H1EaSql::isHash(this.sessionUid)) {
            return this.fail("SESSION_HASH_UNAVAILABLE");
        }

        for (int i = 0; i < symbols.size(); i++) {
            SymbolNameInfo *symbol = symbols.getSymbolNameInfo(i);
            if (symbol.symbolName == _Symbol) {
                this.chartSymbolIndex = i;
            }
            this.controllers[i] = new H1EaController();
            if (this.controllers[i] == NULL
                    || !this.controllers[i].initializePreparation(symbol.symbolName)) {
                return this.fail("SYMBOL_INITIALIZATION_FAILED: " + symbol.symbolName);
            }

            if (!this.controllers[i].initializePersistencePreparation(fromLotSize,
                    fromMaxInitialStopLossPips, fromTesterTradeStartTime, this.sessionUid)) {
                H1EaRestorationState state;
                this.controllers[i].getRestorationState(state);
                return this.fail("SYMBOL_CONFIGURATION_OR_LOCK_FAILED: " + symbol.symbolName + " " + state.reason);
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
     * 親だけが1秒Timerを開始する。子のイベント入口は使用しない。
     */
    bool startTimer() {
        if (!this.started) {
            return false;
        }

        if (this.timerStarted) {
            return true;
        }

        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (!this.controllers[i].canEnableProtection()) {
                return this.fail("PROTECTION_INITIALIZATION_NOT_READY: " + this.controllers[i].getSymbolName());
            }
        }

        if (!this.updateEventTimer(false)) {
            return this.fail("TIMER_START_FAILED: " + IntegerToString(GetLastError()));
        }

        this.timerStarted = true;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            this.controllers[i].enableProtection();
            this.controllers[i].enableEntry();
        }

        return true;
    }

    /**
     * 全通貨の保護を先に実行し、重い履歴準備とトレイル/Entry分析は最大1通貨へ制限する。
     */
    void onTimer() {
        if (!this.started || !this.timerStarted || this.fastWarmupActive) {
            return;
        }

        ulong timerStartedMicros = GetMicrosecondCount();
        ulong operationStartedMicros = GetMicrosecondCount();
        this.fastWarmupActive = this.processFastTesterWarmup();
        this.logSlowOperation("ALL", "onTimer.processFastTesterWarmup", operationStartedMicros);
        if (this.fastWarmupActive) {
            this.lastProtectionClock = 0;
            this.lastProtectionGapMs = 0;
            this.recordTimerDuration(timerStartedMicros);
            return;
        }

        // 履歴巡回の順番を待たず、全通貨のLeaseを毎イベント確認する。
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            operationStartedMicros = GetMicrosecondCount();
            this.controllers[i].processPersistencePreparation();
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.processPersistencePreparation", operationStartedMicros);

            operationStartedMicros = GetMicrosecondCount();
            this.logRestorationState(i);
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.logRestorationState", operationStartedMicros);
        }

        this.recordProtectionPass();
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            operationStartedMicros = GetMicrosecondCount();
            datetime barTime = iTime(this.controllers[i].getSymbolName(), PERIOD_H1, 0);
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.protection.iTime", operationStartedMicros);

            operationStartedMicros = GetMicrosecondCount();
            this.controllers[i].processProtection(barTime);
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.processProtection", operationStartedMicros);
        }

        H1EaScheduledCandidate candidate;
        this.selectScheduledCandidate(candidate);
        this.processScheduledCandidate(candidate, __FUNCTION__);

        this.recordTimerDuration(timerStartedMicros);
    }

    /**
     * TickでTesterの周期復帰を確認し、チャート通貨の保護を補助する。分析・Entryは行わない。
     */
    void onTick() {
        if (!this.started || !this.timerStarted) {
            return;
        }

        bool wasFastWarmup = this.fastWarmupActive;
        this.fastWarmupActive = this.processFastTesterWarmup();
        if (this.fastWarmupActive) {
            this.lastProtectionClock = 0;
            this.lastProtectionGapMs = 0;
            return;
        }

        if (wasFastWarmup || !this.eventTimer.isNormalReady()) {
            // 高速終了・Timer復帰失敗時も、他通貨の保護を次のTimer待ちにしない。
            this.recordProtectionPass();
            for (int i = 0; i < ArraySize(this.controllers); i++) {
                this.controllers[i].processPersistencePreparation();
                this.controllers[i].processProtection(iTime(this.controllers[i].getSymbolName(), PERIOD_H1, 0));
            }

            return;
        }

        if (this.chartSymbolIndex < 0) {
            return;
        }

        H1EaController *symbolController = this.controllers[this.chartSymbolIndex];
        symbolController.processPersistencePreparation();
        symbolController.processProtection(iTime(symbolController.getSymbolName(), PERIOD_H1, 0));
    }

    /**
     * 通知の銘柄・記憶済み識別子・broker ticketの順に対象を特定して軽量受付する。
     * 帰属不明時は全通貨へ照合予約を出す。ここで分析・照合・送信は行わない。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (!this.started || !this.timerStarted) {
            return;
        }

        if (this.fastWarmupActive) {
            // Tickが途絶えても通知キューを次のTimerで処理できるよう再開する。
            this.updateEventTimer(false);
            this.fastWarmupActive = false;
            this.lastWarmupPreparationTime = 0;
        }

        string symbol = H1EaTradeTransactionRouter::explicitSymbol(fromTransaction, fromRequest);
        if (symbol != "") {
            int symbolIndex = this.findSymbolIndex(symbol);
            if (symbolIndex >= 0) {
                this.controllers[symbolIndex].queueTradeTransaction(fromTransaction, fromRequest, fromResult);
            }
            return;
        }

        int matchedIndex = -1;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (this.controllers[i].matchesTradeTransaction(fromTransaction, fromRequest, fromResult)) {
                if (matchedIndex >= 0) {
                    this.requestAllReconciliation();
                    return;
                }

                matchedIndex = i;
            }
        }

        if (matchedIndex >= 0) {
            this.controllers[matchedIndex].queueTradeTransaction(fromTransaction, fromRequest, fromResult);
            return;
        }

        symbol = H1EaTradeTransactionRouter::resolveSymbol(fromTransaction, fromRequest, fromResult);
        if (symbol != "") {
            int symbolIndex = this.findSymbolIndex(symbol);
            if (symbolIndex >= 0) {
                this.controllers[symbolIndex].queueTradeTransaction(fromTransaction, fromRequest, fromResult);
            }
            return;
        }

        this.requestAllReconciliation();
    }

    /**
     * 登録済み通貨数を返す。部分的な初期化を成功扱いしない。
     */
    virtual int getSymbolCount() const {
        if (!this.started) {
            return 0;
        }

        return ArraySize(this.controllers);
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

    /**
     * 全28通貨をまとめた起動IDを返す。
     */
    string getSessionUid() { return this.sessionUid; }

    /**
     * 起動・Timer設定が失敗した理由を返す。
     */
    string getLastError() { return this.lastError; }

    /**
     * 親のTimerを止め、作成済みの全通貨Controllerを一度ずつ解放する。
     */
    void shutdown(const int fromReason) {
        if (this.started && (this.timerCount > 0 || this.warmupCount > 0)) {
            this.logRuntimeMetrics(true);
        }

        if (this.timerStarted) {
            EventKillTimer();
            this.timerStarted = false;
        }
        this.eventTimer.reset();
        this.fastWarmupActive = false;
        this.started = false;

        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (this.controllers[i] != NULL) {
                this.controllers[i].shutdown(fromReason);
                delete this.controllers[i];
                this.controllers[i] = NULL;
            }
        }

        this.scheduler.reset();
        this.chartSymbolIndex = -1;
    }

private:
    /** 子に待機予約を設定済み、または予約解除の再試行が必要な場合true。 */
    bool warmupReservationsPending;

    /** Tick起点で28通貨を最後に準備したテスト内時刻。0は未実行。 */
    datetime lastWarmupPreparationTime;

    /** 固定28通貨それぞれが所有する独立したController。 */
    H1EaController *controllers[28];

    /** 全通貨の登録を完了したか。 */
    bool started;

    /** 親のイベント処理を開始済みか。待機中のTimer停止でもtrueを保持する。 */
    bool timerStarted;

    /** Testerの売買開始日時。0は準備期間なし。 */
    datetime testerTradeStartTime;

    /** 直前イベントで高速準備が安全に成立したか。 */
    bool fastWarmupActive;

    /** 親だけが操作するTimer設定状態。 */
    H1EaEventTimer eventTimer;

    /** 通貨の巡回順とトレイル連続回数。 */
    H1EaSymbolScheduler scheduler;

    /** Tick補助対象。チャート通貨が対象外なら-1。 */
    int chartSymbolIndex;

    /** 最新の失敗理由。終了処理後も保持する。 */
    string lastError;

    /** 28通貨共通の起動ID。設定hashやLIVE復元キーには含めない。 */
    string sessionUid;

    /** 同一のDB待機ログを繰り返さないための通貨別状態。 */
    string lastRestorationStatus[28];

    /** 全体の起動・状態変化ログ。 */
    Logger logger;

    /**
     * Entry候補決定後も全銘柄を観測し、各銘柄の待機開始時刻を維持する。
     */
    void selectScheduledCandidate(H1EaScheduledCandidate &fromCandidate) {
        ulong operationStartedMicros;
        this.scheduler.beginCycle(TimeCurrent(), ArraySize(this.controllers));
        int entrySymbolIndex = -1;
        datetime entryBarTime = 0;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            int candidateIndex = this.scheduler.entryIndex(i);
            operationStartedMicros = GetMicrosecondCount();
            datetime candidateBar = this.controllers[candidateIndex].getPendingEntryBar();
            this.logSlowOperation(this.controllers[candidateIndex].getSymbolName(),
                "onTimer.getPendingEntryBar", operationStartedMicros);
            H1EaPreparationState candidateState;
            this.controllers[candidateIndex].getPreparationState(candidateState);
            // H1未取得通貨の準備も同じ巡回へ含め、Entry待ちが多いときの放置を防ぐ。
            bool preparationPending = !candidateState.resourcesInitialized || candidateState.h1BarTime <= 0;
            if (entrySymbolIndex < 0 && (candidateBar > 0 || preparationPending)) {
                entrySymbolIndex = candidateIndex;
                entryBarTime = candidateBar;
            }
        }

        int trailSymbolIndex = -1;
        datetime trailBarTime = 0;
        // トレイル分析が続く場合も、3タスク目にはEntryまたは履歴へ枠を渡す。
        if (this.scheduler.canRunTrail()) {
            for (int i = 0; i < ArraySize(this.controllers); i++) {
                int candidateIndex = this.scheduler.trailIndex(i);
                operationStartedMicros = GetMicrosecondCount();
                trailBarTime = this.controllers[candidateIndex].getPendingTrailBar();
                this.logSlowOperation(this.controllers[candidateIndex].getSymbolName(),
                    "onTimer.getPendingTrailBar", operationStartedMicros);
                if (trailBarTime > 0) {
                    trailSymbolIndex = candidateIndex;
                    break;
                }
            }
        }

        fromCandidate.symbolIndex = this.scheduler.selectSymbol(trailSymbolIndex, entrySymbolIndex);
        fromCandidate.entrySymbolIndex = entrySymbolIndex;
        fromCandidate.entryBarTime = entryBarTime;
        fromCandidate.trailBarTime = trailBarTime;
    }

    /**
     * 選択した一銘柄を準備・復元し、トレイルとEntryの一方だけを処理する。
     */
    void processScheduledCandidate(const H1EaScheduledCandidate &fromCandidate, const string fromMethod) {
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
     * Testerで明示された売買開始日時より前か返す。LIVEと0指定には適用しない。
     */
    bool isBeforeTesterTradeStart() {
        return Util::isStrategyTester() && this.testerTradeStartTime > 0
            && TimeCurrent() < this.testerTradeStartTime;
    }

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
     * 親Timerを更新する。通常周期の復帰失敗時も、全通貨のDB保守待ちを解除する。
     */
    bool updateEventTimer(const bool fromFastWarmup) {
        bool resetMaintenance = false;
        bool updated = this.eventTimer.update(fromFastWarmup, this.timerLogger, resetMaintenance);
        if (resetMaintenance || (!fromFastWarmup && this.fastWarmupActive)) {
            for (int i = 0; i < ArraySize(this.controllers); i++) {
                if (this.controllers[i] != NULL) {
                    this.controllers[i].resetScheduledMaintenance();
                }
            }
        }

        return updated;
    }

    /**
     * 全通貨の空状態を確認し、Tester開始前だけTimerを止めてTickで準備する。
     * 各Runの予約に成功してからTimerを停止し、通常処理への復帰は予約解除後に行う。
     */
    bool processFastTesterWarmup() {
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

    /**
     * 登録銘柄との完全一致だけで振り分ける。
     */
    int findSymbolIndex(const string fromSymbol) {
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            if (this.controllers[i].getSymbolName() == fromSymbol) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 帰属不明時は予約のみ全通貨へ渡し、実際の照合はTimer/Tickへ回す。
     */
    void requestAllReconciliation() {
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            this.controllers[i].requestTradeReconciliation();
        }
    }

    /**
     * 復元状態の変化だけを記録する。pending状態はDBからの読取値として扱う。
     */
    void logRestorationState(const int fromIndex) {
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

    /**
     * 原因を保持し、途中まで作成した子を解放して初期化を拒否する。
     */
    bool fail(const string fromReason) {
        this.lastError = fromReason;
        this.logger.error(__FUNCTION__, fromReason);
        this.shutdown(REASON_INITFAILED);

        return false;
    }
};

#endif
