//+------------------------------------------------------------------+
//|                                               M5EaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_CONTROLLER_MQH
#define MSTNGM5EA_CONTROLLER_MQH

#include <MstngEaCommon\Runtime\EaIntradayEventProcessor.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>
#include <MstngM5Ea\Persistence\M5EaPersistenceService.mqh>
#include <MstngM5Ea\Runtime\M5EaDecisionBuilder.mqh>
#include <MstngM5Ea\Runtime\M5EaEventTimer.mqh>
#include <MstngM5Ea\Runtime\M5EaInstanceLock.mqh>
#include <MstngM5Ea\Runtime\M5EaOperationLogger.mqh>
#include <MstngM5Ea\Strategy\M5EaStrategy.mqh>
#include <MstngM5Ea\Trade\M5EaTradePolicy.mqh>

/**
 * M5の判定と専用DBを、共通の回数管理・発注・復元へ接続する。
 * 判定の確定と保存を発注より先に行い、保護処理はEntryと独立して実行する。
 */
class M5EaController : public EaIntradayEventProcessor<M5EaConfig, M5EaOperationLogger, M5EaInstanceLock,
        M5EaPersistenceService, M5EaRunEntity, M5EaDecisionEntity, M5EaTradePolicy,
        M5EaStrategy, M5EaStrategySnapshot, M5EaDecisionBuilder> {
public:
    /**
     * 発注権限のない未初期化状態を作る。
     */
    M5EaController() {
        this.deferredWarmup = false;
        this.timerReady = false;
        this.initializePersistenceState(PERIOD_M5);
        this.lastWarmupLogTime = 0;
        this.lastWarmupLogText = "";
    }

    /**
     * 設定・排他・保存状態を準備する。初期化中に注文は送らない。
     */
    bool initialize(const string fromSymbol, const M5EaSettings &fromSettings) {
        if (!this.beginInitialization()) {
            return false;
        }

        if (!this.config.initialize(fromSymbol, fromSettings)) {
            this.logger.error("M5EaController.initialize", this.config.lastError);
            return false;
        }

        this.logger.initialize(this.config.symbolName, this.config.magicNumber, this.config.runUid);

        this.tradePolicy.setTrailStopLossBufferPips(this.config.trailStopLossBufferPips);

        if (!this.strategy.initialize(this.config)) {
            this.logger.error("M5EaController.initialize", this.strategy.getLastError());
            return false;
        }

        if (!this.prepareRun()) {
            return false;
        }

        this.deferredWarmup = this.config.parentSessionUid == ""
            && this.config.isBeforeTesterTradeStart(TimeCurrent())
            && PositionsTotal() == 0 && OrdersTotal() == 0;
        if (this.deferredWarmup) {
            this.logger.info("M5EaController.initialize", "PREPARING DB_AND_TIMER_DEFERRED");
        } else {
            this.recoveryStartedAt = TimeLocal();
        }

        return this.startPersistence(this.deferredWarmup);
    }

    /**
     * 起動時の状態に合わせてイベントTimerを開始する。
     */
    bool startTimer() {
        if (!this.started) {
            return false;
        }

        if (this.deferredWarmup) {
            return true;
        }

        return this.updateEventTimer(false);
    }

    /**
     * 最後の保存・無発注照合を行い、建玉とbroker SLを残して終了する。
     */
    void shutdown(const int fromReason) {
        this.timerReady = false;
        this.eventTimer.reset();

        this.stopRun(fromReason);
        this.deferredWarmup = false;
        this.releaseRun();
    }

private:
    /**
     * 遅延準備中はTickでのみ履歴を更新し、通常処理の再開前にタイマーを切り替える。
     */
    virtual bool prepareEvent(const bool fromTick) {
        if (this.continueDeferredWarmup()) {
            if (fromTick) {
                this.processTesterWarmup();
            }

            return false;
        }

        this.updateEventTimer(false);

        return true;
    }

    /** Testerの空の準備期間だけDBとTimerの開始を保留する。通常管理へ移行後は戻さない。 */
    bool deferredWarmup;

    /** Timer設定成功状態。 */
    bool timerReady;

    /** Tester準備中の履歴待ちログの最終出力時刻。 */
    datetime lastWarmupLogTime;

    /** Tester準備中の履歴待ちログの最終状態。 */
    string lastWarmupLogText;

    /** 通常管理開始後のTimer設定と再試行管理。 */
    M5EaEventTimer eventTimer;

    /**
     * Tester準備中は履歴確認だけを許可する。売買開始かbrokerの保有・注文で通常管理へ移る。
     * DB接続期限を移行時に一度だけ開始し、失敗後の再試行でも延長しない。
     */
    bool continueDeferredWarmup() {
        if (!this.deferredWarmup) {
            return false;
        }

        if (this.config.isBeforeTesterTradeStart(TimeCurrent())
                && this.instanceLock.isHeld() && PositionsTotal() == 0 && OrdersTotal() == 0) {
            return true;
        }

        this.deferredWarmup = false;
        this.recoveryStartedAt = TimeLocal();
        this.run.startedAt = this.recoveryStartedAt;
        this.nextMaintenanceTick = 0;
        this.logger.info("M5EaController.continueDeferredWarmup", "ACTIVATING DB_AND_TIMER");

        return false;
    }

    /**
     * 通常管理の1秒Timerを設定し、更新失敗中は新規Entryを保留する。
     * 既存ポジションのTick起点の保護はTimer復旧待ちでも止めない。
     */
    bool updateEventTimer(const bool fromFastWarmup) {
        bool resetMaintenance = false;
        this.timerReady = this.eventTimer.update(fromFastWarmup, this.logger, resetMaintenance);
        if (resetMaintenance) {
            // Timer設定失敗時もDB復旧・未保存イベントの保守待ちを解除する。
            this.nextMaintenanceTick = 0;
        }

        return this.timerReady;
    }

    /**
     * 分析成功バーの初回だけJudgeを確定し、原子的保存成功後に送信する。
     */
    virtual void evaluateEntry() {
        if (!this.canEvaluateEntry(this.eventTimer, this.executorRestored, this.timerReady)) {
            return;
        }

        this.evaluateCurrentBar(this.config.initialStopLossBufferPips);
    }

    /**
     * 同じ分析エラーは同一バーで重複出力しない。
     * Tester準備中だけ、状態変化は最短1時間・同一状態は1日間隔にまとめる。
     */
    virtual void logAnalysisWait(const datetime fromBar) {
        string reason = this.strategy.getLastError();
        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            string message = reason + " " + this.strategy.getHistoryStatusText();
            datetime now = TimeCurrent();
            long elapsedSeconds = (long)(now - this.lastWarmupLogTime);
            if (this.lastWarmupLogText != "" && elapsedSeconds >= 0 && elapsedSeconds < 86400
                    && (message == this.lastWarmupLogText || elapsedSeconds < 3600)) {
                return;
            }

            this.lastWarmupLogText = message;
            this.lastWarmupLogTime = now;
        }

        if (!this.entryController.recordAnalysisWait(fromBar, reason)) {
            return;
        }

        this.logger.info("M5EaController.evaluateEntry", "M5=" + IntegerToString(fromBar)
            + " " + reason + " " + this.strategy.getHistoryStatusText());
    }
};

#endif
