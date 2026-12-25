//+------------------------------------------------------------------+
//|                                    ZigZagElliotEaIntradayAll.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaMonitorState.mqh>
#include <MstngEaCommon\Runtime\EaMultiSymbolController.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>

/** M5で1回の巡回に処理できる最大件数。 */
const int zigZagEaM5CycleLimit = 4;

/** M15で1回の巡回に処理できる最大件数。 */
const int zigZagEaM15CycleLimit = 2;

/** 2件目以降の開始前に確認する経過時間の上限。 */
const ulong zigZagEaCycleBudgetUs = 100000;

/**
 * 分足の親Timer。開始と終了は全通貨Controllerだけが所有する。
 */
class ZigZagElliotEaTimer : public EaEventTimer {
public:
    /**
     * 通常の1秒周期だけを許可する。
     */
    template<typename OperationLogger>
    bool update(const bool fromFast, OperationLogger &fromLogger, bool &fromReset) {
        fromReset = false;

        return !fromFast && this.startNormal();
    }
};

/**
 * 全通貨共通の保護・通知・巡回を利用し、分足の分析を時間内に分散する。
 * 親の診断ログには既存のH1監視構造体の共通集計欄だけを使用する。
 */
template<typename Child, typename OperationLogger>
class ZigZagElliotEaIntradayAll : public EaMultiSymbolController<Child, ZigZagElliotEaTimer, OperationLogger, EaMonitorState> {
public:
    /**
     * 選択した時間足で1つの親を作る。
     */
    ZigZagElliotEaIntradayAll()
            : EaMultiSymbolController<Child, ZigZagElliotEaTimer, OperationLogger, EaMonitorState>(
                _Period, TimeUtil::convertTimeFrameToString(_Period)) {
        this.analysisCount = 0;
        this.lastAnalysisMicros = 0;
        this.maxAnalysisMicros = 0;
    }

    /**
     * 通貨ごとの排他・DB・復元を準備し、起動済みRunの管理権を延長する。
     */
    bool initialize(const ZigZagElliotEaConfig &fromConfig, EaSymbolRegistry *fromRegistry = NULL) {
        if (this.started) {
            return false;
        }

        this.testerTradeStartTime = fromConfig.trade.testerTradeStartTime;
        string mode = "LIVE";
        if (Util::isStrategyTester()) {
            mode = "TESTER";
        }

        EaSymbolRegistry localRegistry;
        EaSymbolRegistry *symbols = fromRegistry;
        if (symbols == NULL) {
            symbols = GetPointer(localRegistry);
        }

        if (!this.prepareSymbols(symbols, mode)) {
            return false;
        }

        for (int i = 0; i < symbols.size(); i++) {
            string symbol = symbols.nameAt(i);
            if (!this.registerSymbol(i, symbol)) {
                return false;
            }

            if (!this.controllers[i].configure(symbol, fromConfig, this.sessionUid, false)) {
                return this.fail("SYMBOL_CONFIGURATION_OR_LOCK_FAILED: " + symbol);
            }

            for (int j = 0; j < i; j++) {
                this.controllers[j].processPersistencePreparation();
            }
        }

        this.timerLogger.initialize(_Symbol, 0, this.sessionUid);
        this.started = true;

        return true;
    }

    /**
     * 定期ログにはメモリ上の状態だけを集計する。
     */
    virtual void getMonitorState(EaMonitorState &fromState) override {
        fromState.reset();
        fromState.symbolCount = this.getSymbolCount();
        fromState.serverTime = TimeCurrent();
        fromState.analysisCount = this.analysisCount;
        fromState.lastAnalysisMicros = this.lastAnalysisMicros;
        fromState.maxAnalysisMicros = this.maxAnalysisMicros;
        this.fillMonitorMetrics(fromState);
        for (int i = 0; i < fromState.symbolCount; i++) {
            this.collectSymbolState(i, fromState);
        }
    }

protected:
    /**
     * H1専用の高速予約は使用しない。
     */
    virtual bool processFastTesterWarmup() override {
        return false;
    }

    /**
     * 履歴の準備も通常の未確定足で行う。
     */
    virtual bool isPreparationPending(const int fromIndex) override {
        return false;
    }

    /**
     * 履歴待ちは各分足Controllerの判定ログを使用する。
     */
    virtual void logHistoryWaitSummary() override {
    }

    /**
     * 接続と復元のエラーは各Runのログを使用する。
     */
    virtual void logRestorationState(const int fromIndex) override {
    }

    /**
     * M5は最大4件、M15は最大2件に制限し、100ms経過後には次の処理を開始しない。
     */
    virtual void processScheduledCandidate(const EaScheduledCandidate &fromCandidate,
            const string fromMethod) override {
        int limit = this.cycleLimit();

        ulong cycleStart = GetMicrosecondCount();
        EaScheduledCandidate candidate = fromCandidate;
        for (int i = 0; i < limit; i++) {
            if (i > 0) {
                if (!this.canContinueCycle(cycleStart)) {
                    break;
                }

                this.selectScheduledCandidate(candidate);
            }

            if (!this.executeCandidate(candidate, fromMethod)) {
                break;
            }
        }
    }

private:
    /** 分析・準備の巡回件数。 */
    ulong analysisCount;

    /** 直近の分析・準備時間。 */
    ulong lastAnalysisMicros;

    /** 最長の分析・準備時間。 */
    ulong maxAnalysisMicros;

    /**
     * 通貨ごとの履歴準備、稼働区分、取引有無を独立して集計する。
     */
    void collectSymbolState(const int fromIndex, EaMonitorState &fromState) {
        bool historyReady = this.controllers[fromIndex].hasScheduledHistory();
        if (historyReady) {
            fromState.historyReadyCount++;
        }

        if (!this.controllers[fromIndex].isScheduledReady() || this.entrySuspended[fromIndex]) {
            fromState.stoppedCount++;
        } else if (this.isBeforeTesterTradeStart() || !historyReady) {
            fromState.preparingCount++;
        } else {
            fromState.watchingCount++;
        }

        if (this.controllers[fromIndex].hasScheduledTrade()) {
            fromState.activeTradeCount++;
        }
    }

    /**
     * 2件目以降の候補を選ぶ直前に時間上限を確認する。
     */
    bool canContinueCycle(const ulong fromCycleStart) const {
        return GetMicrosecondCount() - fromCycleStart < zigZagEaCycleBudgetUs;
    }

    /**
     * トレイルを優先し、通常Timerが準備できた場合だけEntryを処理する。
     * @return 処理する候補がなければfalse。
     */
    bool executeCandidate(const EaScheduledCandidate &fromCandidate, const string fromMethod) {
        Child *child = this.controllers[fromCandidate.symbolIndex];
        ulong before = GetMicrosecondCount();
        if (fromCandidate.trailBarTime > 0) {
            child.processScheduledTrail(fromCandidate.trailBarTime);
        } else if (fromCandidate.entryBarTime > 0 && this.eventTimer.isNormalReady()) {
            child.processScheduledEntry(fromCandidate.entryBarTime, child.entryBuffer());
        } else {
            return false;
        }

        this.recordAnalysisDuration(before);
        this.logSlowOperation(child.getSymbolName(), fromMethod, before);

        return true;
    }

    /**
     * 実行した候補だけを対象に件数・直近時間・最大時間を更新する。
     */
    void recordAnalysisDuration(const ulong fromStarted) {
        this.lastAnalysisMicros = GetMicrosecondCount() - fromStarted;
        this.analysisCount++;
        if (this.lastAnalysisMicros > this.maxAnalysisMicros) {
            this.maxAnalysisMicros = this.lastAnalysisMicros;
        }
    }

    /**
     * 保護を先に済ませた後の分析件数を時間足別に制限する。
     */
    int cycleLimit() const {
        if (this.timeFrame == PERIOD_M5) {
            return zigZagEaM5CycleLimit;
        }

        return zigZagEaM15CycleLimit;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH
