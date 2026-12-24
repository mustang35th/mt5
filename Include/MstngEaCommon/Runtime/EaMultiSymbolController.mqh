//+------------------------------------------------------------------+
//|                                      EaMultiSymbolController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_MULTI_SYMBOL_CONTROLLER_MQH
#define MSTNG_EA_MULTI_SYMBOL_CONTROLLER_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Runtime\EaMultiSymbolMetrics.mqh>
#include <MstngEaCommon\Runtime\EaMultiSymbolSession.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>
#include <MstngEaCommon\Runtime\EaSymbolScheduler.mqh>
#include <MstngEaCommon\Runtime\EaTradeTransactionRouter.mqh>

/**
 * 全通貨EAの子Controller、親Timer、保護優先の巡回と取引通知を管理する。
 * 時間足別の初期化・準備・分析は派生クラスで行い、子のTimerは開始しない。
 */
template<typename ControllerType, typename TimerType, typename LoggerType, typename MonitorState>
class EaMultiSymbolController : public EaMultiSymbolMetrics<LoggerType, MonitorState> {
public:
    /**
     * 他の時間足での保護・決済照合中は対象通貨の新規判定だけを保留する。
     */
    void setEntrySuspended(const string fromSymbol, const bool fromSuspended) {
        if (!this.started) {
            return;
        }

        int index = this.findSymbolIndex(fromSymbol);
        if (index >= 0) {
            this.entrySuspended[index] = fromSuspended;
        }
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
     * 全通貨の保護を先に実行し、履歴準備とトレイル/Entry分析は時間足ごとの上限で巡回する。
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
            datetime barTime = iTime(this.controllers[i].getSymbolName(), this.timeFrame, 0);
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.protection.iTime", operationStartedMicros);

            operationStartedMicros = GetMicrosecondCount();
            this.controllers[i].processProtection(barTime);
            this.logSlowOperation(this.controllers[i].getSymbolName(),
                "onTimer.processProtection", operationStartedMicros);
        }

        EaScheduledCandidate candidate;
        this.selectScheduledCandidate(candidate);
        this.processScheduledCandidate(candidate, this.logSource(__FUNCTION__));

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
                this.controllers[i].processProtection(iTime(this.controllers[i].getSymbolName(), this.timeFrame, 0));
            }

            return;
        }

        if (this.chartSymbolIndex < 0) {
            return;
        }

        ControllerType *symbolController = this.controllers[this.chartSymbolIndex];
        symbolController.processPersistencePreparation();
        symbolController.processProtection(iTime(symbolController.getSymbolName(), this.timeFrame, 0));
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

        string symbol = EaTradeTransactionRouter::explicitSymbol(fromTransaction, fromRequest);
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

        symbol = EaTradeTransactionRouter::resolveSymbol(fromTransaction, fromRequest, fromResult);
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

protected:
    /**
     * 子ControllerとTimerの所有状態を初期化する。
     */
    EaMultiSymbolController(const ENUM_TIMEFRAMES fromTimeFrame, const string fromLabel) {
        this.timeFrame = fromTimeFrame;
        this.timeFrameLabel = fromLabel;
        this.controllerName = fromLabel + "EaMultiSymbolController";
        this.started = false;
        this.timerStarted = false;
        this.fastWarmupActive = false;
        this.lastWarmupPreparationTime = 0;
        this.resetMonitorMetrics();
        this.testerTradeStartTime = 0;
        this.scheduler.reset();
        this.chartSymbolIndex = -1;
        this.lastError = "";
        this.sessionUid = "";
        this.logger.setSymbolNameAndTimeFrame(_Symbol, fromTimeFrame);
        this.logger.setLevel(LOG_INFO);
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            this.controllers[i] = NULL;
            this.entrySuspended[i] = false;
        }
    }

    /**
     * チャートと全銘柄を検証し、子を作る前に今回のセッションを確定する。
     */
    bool prepareSymbols(EaSymbolRegistry &fromSymbols, const string fromSourceMode) {
        if (_Period != this.timeFrame) {
            return this.fail(this.timeFrameLabel + "_CHART_REQUIRED");
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            return this.fail("OPTIMIZATION_NOT_SUPPORTED");
        }

        string registryError = fromSymbols.ensure(ArraySize(this.controllers));
        if (registryError != "") {
            return this.fail(registryError);
        }

        this.sessionUid = EaMultiSymbolSession::create(this.timeFrameLabel, fromSourceMode);
        if (!EaSql::isHash(this.sessionUid)) {
            return this.fail("SESSION_HASH_UNAVAILABLE");
        }

        return true;
    }

    /**
     * 検証済みリストの順に子を登録する。失敗時の解放は親が引き受ける。
     */
    bool registerSymbol(const int fromIndex, const string fromSymbol) {
        if (fromSymbol == _Symbol) {
            this.chartSymbolIndex = fromIndex;
        }

        this.entrySuspended[fromIndex] = false;
        this.controllers[fromIndex] = new ControllerType();
        if (this.controllers[fromIndex] == NULL
                || !this.controllers[fromIndex].initializePreparation(fromSymbol)) {
            return this.fail("SYMBOL_INITIALIZATION_FAILED: " + fromSymbol);
        }

        return true;
    }

    /**
     * Testerで明示された売買開始日時より前か返す。LIVEと0指定には適用しない。
     */
    bool isBeforeTesterTradeStart() {
        return Util::isStrategyTester() && this.testerTradeStartTime > 0
            && TimeCurrent() < this.testerTradeStartTime;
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
     * 原因を保持し、途中まで作成した子を解放して初期化を拒否する。
     */
    bool fail(const string fromReason) {
        this.lastError = fromReason;
        this.logger.error(this.logSource(__FUNCTION__), fromReason);
        this.shutdown(REASON_INITFAILED);

        return false;
    }

    /**
     * テスターの高速準備を実行し、通常の保護巡回を休止するか返す。
     */
    virtual bool processFastTesterWarmup() = 0;

    /**
     * 基準足の履歴や分析資源の準備待ちか返す。
     */
    virtual bool isPreparationPending(const int fromIndex) = 0;

    /**
     * 保護巡回後に選ばれた候補から時間足別の分析を開始する。
     */
    virtual void processScheduledCandidate(const EaScheduledCandidate &fromCandidate, const string fromMethod) = 0;

    /**
     * 復元状態が変化した通貨の運用ログを残す。
     */
    virtual void logRestorationState(const int fromIndex) = 0;

    /** Tick起点で28通貨を最後に準備したテスト内時刻。0は未実行。 */
    datetime lastWarmupPreparationTime;

    /** 固定28通貨それぞれが所有する独立したController。 */
    ControllerType *controllers[MSTNG_EA_SYMBOL_COUNT];

    /** 全通貨の登録を完了したか。 */
    bool started;

    /** 親のイベント処理を開始済みか。待機中のTimer停止でもtrueを保持する。 */
    bool timerStarted;

    /** Testerの売買開始日時。0は準備期間なし。 */
    datetime testerTradeStartTime;

    /** 直前イベントで高速準備が安全に成立したか。 */
    bool fastWarmupActive;

    /** 親だけが操作するTimer設定状態。 */
    TimerType eventTimer;

    /** 通貨の巡回順とトレイル連続回数。 */
    EaSymbolScheduler scheduler;

    /** Tick補助対象。チャート通貨が対象外なら-1。 */
    int chartSymbolIndex;

    /** 最新の失敗理由。終了処理後も保持する。 */
    string lastError;

    /** 28通貨共通の起動ID。設定hashやLIVE復元キーには含めない。 */
    string sessionUid;

    /** 全体の起動・状態変化ログ。 */
    Logger logger;

    /** 旧時間足の保有を管理している間の通貨別の新規判定停止。 */
    bool entrySuspended[MSTNG_EA_SYMBOL_COUNT];

    /** チャート検証・保護・巡回で共通の基準足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** セッションとエラーに使う時間足名。 */
    string timeFrameLabel;

    /**
     * Entry候補決定後も全銘柄を観測し、各銘柄の待機開始時刻を維持する。
     */
    void selectScheduledCandidate(EaScheduledCandidate &fromCandidate) {
        ulong operationStartedMicros;
        this.scheduler.beginCycle(TimeCurrent(), ArraySize(this.controllers), this.timeFrame);
        int entrySymbolIndex = -1;
        datetime entryBarTime = 0;
        for (int i = 0; i < ArraySize(this.controllers); i++) {
            int candidateIndex = this.scheduler.entryIndex(i);
            operationStartedMicros = GetMicrosecondCount();
            datetime candidateBar = 0;
            if (!this.entrySuspended[candidateIndex]) {
                candidateBar = this.controllers[candidateIndex].getPendingEntryBar();
            }

            this.logSlowOperation(this.controllers[candidateIndex].getSymbolName(),
                "onTimer.getPendingEntryBar", operationStartedMicros);
            bool preparationPending = this.isPreparationPending(candidateIndex);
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

private:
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
};

#endif // MSTNG_EA_MULTI_SYMBOL_CONTROLLER_MQH
