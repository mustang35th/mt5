//+------------------------------------------------------------------+
//|                                    ZigZagElliotEaIntradayAll.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaCyclePolicy.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaIntradayMonitor.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaMonitorState.mqh>
#include <MstngEaCommon\Runtime\EaMultiSymbolController.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>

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
            if (!this.initializeSymbol(i, symbols.nameAt(i), fromConfig)) {
                return false;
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
        this.monitor.fillTiming(fromState);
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
        int limit = ZigZagElliotEaCyclePolicy::cycleLimit(this.timeFrame);

        ulong cycleStart = GetMicrosecondCount();
        EaScheduledCandidate candidate = fromCandidate;
        for (int i = 0; i < limit; i++) {
            if (i > 0) {
                if (!ZigZagElliotEaCyclePolicy::canContinueCycle(cycleStart)) {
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
    /** 全通貨の分析時間と状態別件数の集計。 */
    ZigZagElliotEaIntradayMonitor monitor;

    /**
     * 登録と起動が成功するたびに、先に起動した銘柄の排他を更新する。
     */
    bool initializeSymbol(const int fromIndex, const string fromSymbol, const ZigZagElliotEaConfig &fromConfig) {
        if (!this.registerSymbol(fromIndex, fromSymbol)) {
            return false;
        }

        if (!this.controllers[fromIndex].configure(fromSymbol, fromConfig, this.sessionUid, false)) {
            return this.fail("SYMBOL_CONFIGURATION_OR_LOCK_FAILED: " + fromSymbol);
        }

        for (int i = 0; i < fromIndex; i++) {
            this.controllers[i].processPersistencePreparation();
        }

        return true;
    }

    /**
     * 監視対象の状態を一度ずつ取得する。停止中は売買開始日時を参照しない。
     */
    void collectSymbolState(const int fromIndex, EaMonitorState &fromState) {
        Child *child = this.controllers[fromIndex];
        bool historyReady = child.hasScheduledHistory();
        bool stopped = !child.isScheduledReady() || this.entrySuspended[fromIndex];
        bool preparing = !stopped && this.isBeforeTesterTradeStart();

        this.monitor.collectSymbolState(historyReady, stopped, preparing, child.hasScheduledTrade(), fromState);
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

        this.monitor.recordAnalysisDuration(before);
        this.logSlowOperation(child.getSymbolName(), fromMethod, before);

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_ALL_MQH
