//+------------------------------------------------------------------+
//|                                     EaIntradayEventProcessor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAINTRADAYEVENTPROCESSOR_MQH
#define MSTNGEACOMMON_RUNTIME_EAINTRADAYEVENTPROCESSOR_MQH

#include <MstngEaCommon\Runtime\EaIntradayEntry.mqh>
#include <MstngEaCommon\Runtime\EaTrailController.mqh>

/**
 * M5・M15の準備完了後のTick保護・Timer保守・Tester履歴準備を順序どおり実行する。
 */
template<typename ConfigType, typename LoggerType, typename LockType, typename StoreType,
        typename RunType, typename DecisionType, typename PolicyType, typename StrategyType,
        typename SnapshotType, typename DecisionBuilder>
class EaIntradayEventProcessor : public EaIntradayEntry<ConfigType, LoggerType, LockType, StoreType,
        RunType, DecisionType, PolicyType, StrategyType, SnapshotType, DecisionBuilder> {
protected:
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
     * 前の判定足の期限切れを保存し、現在足を評価する。通貨強弱待ちの区別はM5のみ。
     */
    void evaluateCurrentBar(const double fromBufferPips) {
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

    /** LIVEの次回Entry評価時刻。 */
    ulong nextEntryTick;

    /** 判定バーごとのトレイル制御。 */
    EaTrailController<SnapshotType> trailController;

    /** 売買開始前に履歴を確認したバー。 */
    datetime lastWarmupBar;
};

#endif
