//+------------------------------------------------------------------+
//|                                              M15EaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_CONTROLLER_MQH
#define MSTNGM15EA_CONTROLLER_MQH

#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngEaCommon\Runtime\EaIntradayEventProcessor.mqh>
#include <MstngM15Ea\Config\M15EaConfig.mqh>
#include <MstngM15Ea\Persistence\M15EaPersistenceService.mqh>
#include <MstngM15Ea\Runtime\M15EaDecisionBuilder.mqh>
#include <MstngM15Ea\Runtime\M15EaInstanceLock.mqh>
#include <MstngM15Ea\Runtime\M15EaOperationLogger.mqh>
#include <MstngM15Ea\Strategy\M15EaStrategy.mqh>
#include <MstngM15Ea\Trade\M15EaTradePolicy.mqh>

/**
 * M15の判定と専用DBを、共通の回数管理・発注・復元へ接続する。
 * 判定の確定と保存を発注より先に行い、保護処理はEntryと独立して実行する。
 */
class M15EaController : public EaIntradayEventProcessor<M15EaConfig, M15EaOperationLogger, M15EaInstanceLock,
        M15EaPersistenceService, M15EaRunEntity, M15EaDecisionEntity, M15EaTradePolicy,
        M15EaStrategy, M15EaStrategySnapshot, M15EaDecisionBuilder> {
public:
    /**
     * 発注権限のない未初期化状態を作る。
     */
    M15EaController() {
        this.initializePersistenceState(PERIOD_M15);
    }

    /**
     * 設定・排他・保存状態を準備する。初期化中に注文は送らない。
     */
    bool initialize(const string fromSymbol, const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime = 0,
            const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        if (!this.beginInitialization()) {
            return false;
        }

        if (!this.config.initialize(fromSymbol, fromLotSize, fromMaxInitialStopLossPips,
                fromTesterTradeStartTime, fromDirectionCorrectionEnabled,
                fromH4MaxFibonacciExpansionPercent, fromH1MaxFibonacciExpansionPercent)) {
            this.logger.error("M15EaController.initialize", this.config.lastError);
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);

        this.strategy.setIndicatorSettings(this.config.indicator);
        if (!this.strategy.initialize(this.config.symbolName, this.config.directionCorrectionEnabled,
                this.config.h4MaxFibonacciExpansionPercent, this.config.h1MaxFibonacciExpansionPercent)) {
            this.logger.error("M15EaController.initialize", this.strategy.getLastError());
            return false;
        }

        if (!this.prepareRun()) {
            return false;
        }

        if (this.config.indicator.enabled) {
            this.run.strategyVersion = "M15_ZIGZAG_ELLIOT_SHARED_ENTRY_V1";
        }

        return this.startPersistence(false);
    }

    /**
     * Lease保守とLIVE評価用に1秒Timerを一度設定する。
     */
    bool startTimer() {
        if (!this.started) {
            return false;
        }

        if (!this.eventTimer.startNormal()) {
            this.logger.error("M15EaController.startTimer", "TIMER_START_FAILED");

            return false;
        }

        return true;
    }

    /**
     * 最後の保存・無発注照合を行い、建玉とbroker SLを残して終了する。
     */
    void shutdown(const int fromReason) {
        this.eventTimer.reset();

        this.stopRun(fromReason);
        this.releaseRun();
    }

private:
    /** Timer設定成功状態。 */
    EaEventTimer eventTimer;

    /**
     * 分析成功バーの初回だけJudgeを確定し、原子的保存成功後に送信する。
     */
    virtual void evaluateEntry() {
        if (!this.canEvaluateEntry(this.eventTimer, this.executorInitialized)) {
            return;
        }

        this.evaluateCurrentBar(m15EaInitialStopLossBufferPips);
    }

    /**
     * 同じ分析エラーは同一バーで重複出力しない。
     */
    virtual void logAnalysisWait(const datetime fromBar) {
        string reason = this.strategy.getLastError();
        if (!this.entryController.recordAnalysisWait(fromBar, reason)) {
            return;
        }

        this.logger.info("M15EaController.evaluateEntry", "M15=" + IntegerToString(fromBar)
            + " " + reason + " " + this.strategy.getHistoryStatusText());
    }
};

#endif
