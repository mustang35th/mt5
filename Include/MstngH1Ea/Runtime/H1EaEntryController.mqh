//+------------------------------------------------------------------+
//|                                          H1EaEntryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EAENTRYCONTROLLER_MQH
#define MSTNGH1EA_RUNTIME_H1EAENTRYCONTROLLER_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <MstngEaCommon\Runtime\EaDecisionAudit.mqh>
#include <MstngEaCommon\Runtime\EaDecisionMapper.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngEaCommon\Runtime\EaEntrySafety.mqh>
#include <MstngEaCommon\Runtime\EaEntrySubmission.mqh>
#include <MstngH1Ea\Runtime\H1EaAnalysisRetryState.mqh>
#include <MstngH1Ea\Runtime\H1EaDecisionBuilder.mqh>
#include <MstngH1Ea\Runtime\H1EaPersistenceLifecycle.mqh>
#include <MstngH1Ea\Strategy\H1EaInitialStopLossDecision.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategy.mqh>

/**
 * H1の履歴準備・分析成功後の判定回数確定・保存と送信を順に実行する。
 */
class H1EaEntryController : public H1EaPersistenceLifecycle {
protected:
    /**
     * 対象バーの最初の分析成功時だけJudge・Entryを確定する。
     */
    void evaluateEntry(const bool fromNormalTimerReady) {
        if (this.config.protectionOnly) {
            return;
        }

        if (this.scheduledTickWarmup) {
            return;
        }

        if (this.config.isBeforeTesterTradeStart(TimeCurrent())) {
            this.processTesterWarmup();
            return;
        }

        if (this.testerWarmupActive) {
            this.testerWarmupActive = false;
            this.logger.info("H1EaController.evaluateEntry", "TESTER_TRADE_PERIOD_STARTED start="
                + TimeToString(this.config.testerTradeStartTime, TIME_DATE | TIME_SECONDS)
                + " current=" + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS));
        }

        if (!fromNormalTimerReady) {
            return;
        }

        if (!this.countsRestored || this.run.id <= 0) {
            return;
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        if (barTime <= 0) {
            return;
        }

        datetime expiredBar = this.entryState.observe(barTime);
        if (expiredBar > 0) {
            H1EaDecisionEntity unavailable;
            this.initializeDecision(unavailable, expiredBar);
            unavailable.reasonCode = "ANALYSIS_UNAVAILABLE";
            if (this.analysisRetry.wasWaitingForStrength(expiredBar)) {
                unavailable.reasonCode = "CURRENCY_STRENGTH_WAIT_EXPIRED";
            }

            this.enqueueDecision(unavailable);
            this.flushDecisions();
        }

        if (this.entryState.isFinalized(barTime)) {
            return;
        }

        if (this.analysisRetry.isWaiting(this.config.isTester, barTime)) {
            return;
        }

        this.analysisRetry.clearRetry();

        H1EaStrategySnapshot snapshot;
        ulong analysisStarted = GetMicrosecondCount();
        if (!this.strategy.analyze(snapshot)) {
            this.recordAnalysisDuration(analysisStarted);
            // 未準備の同一H1だけ最短1秒で再試行し、判定回数はまだ消費しない。
            if (this.config.isTester) {
                this.analysisRetry.scheduleRetry(barTime);
            }
            this.analysisRetry.logAnalysisWait(this.strategy, this.logger, barTime);
            return;
        }

        this.recordAnalysisDuration(analysisStarted);
        this.analysisRetry.clearAnalysisWait(this.strategy, this.logger);
        if (snapshot.h1BarTime != barTime) {
            this.logger.error("H1EaController.evaluateEntry", "ANALYSIS_BAR_CHANGED: Judge未消費で再試行");
            return;
        }

        if (this.persistencePreparation && (!this.entryEnabled || this.restoredDecisionBar != barTime
                || !this.executor.hasCurrentEntryQuote(barTime))) {
            // 分析中のバー切替・気配欠落はJudge回数を消費せず、現在バーの巡回へ戻す。
            return;
        }

        this.finalizeEntry(barTime, snapshot);
    }

    /**
     * 売買開始前はH1ごとの履歴確認だけを行い、波動分析・Judge・Decisionを作らない。
     */
    void processTesterWarmup() {
        if (!this.testerWarmupActive) {
            this.testerWarmupActive = true;
            this.logger.info("H1EaController.processTesterWarmup", "TESTER_WARMUP start="
                + TimeToString(this.config.testerTradeStartTime, TIME_DATE | TIME_SECONDS)
                + " 履歴確認のみ・波動分析・発注・Judge回数消費・Decision保存なし");
        }

        datetime barTime = iTime(this.config.symbolName, PERIOD_H1, 0);
        if (barTime <= 0 || barTime == this.lastWarmupBar) {
            return;
        }

        this.lastWarmupBar = barTime;
        if (!this.strategy.prepareHistory(this.config.testerTradeStartTime)) {
            this.analysisRetry.logAnalysisWait(this.strategy, this.logger, barTime);
            return;
        }

        this.analysisRetry.clearAnalysisWait(this.strategy, this.logger, true);
    }

    /**
     * 分析の実時間だけを記録する。判定周期に実時計の値を使わない。
     */
    void recordAnalysisDuration(const ulong fromStarted) {
        if (!this.persistencePreparation) {
            return;
        }

        this.analysisFinishedMicros = GetMicrosecondCount();
        this.lastAnalysisMicros = this.analysisFinishedMicros - fromStarted;
        if (this.lastAnalysisMicros > this.maxAnalysisMicros) {
            this.maxAnalysisMicros = this.lastAnalysisMicros;
        }
        this.analysisCount++;
    }

    /** 表示・計測専用の分析試行数。 */
    ulong analysisCount;

    /** 最後の分析終了時の実時計。 */
    ulong analysisFinishedMicros;

    /** 分析再試行の期限と待機理由。 */
    H1EaAnalysisRetryState analysisRetry;

    /** 親Timerから専用入口で新規判定を開始できるか。 */
    bool entryEnabled;

    /** 最後の分析実時間。 */
    ulong lastAnalysisMicros;

    /** Testerの開始前分析だけに使う観測バー。Entry状態と共有しない。 */
    datetime lastWarmupBar;

    /** 起動後の最大分析実時間。 */
    ulong maxAnalysisMicros;

    /** 現在バーのDB照会が完了したH1。履歴未取得は0。 */
    datetime restoredDecisionBar;

    /** 既存H1判定の分析アダプター。 */
    H1EaStrategy strategy;

    /** Testerの売買開始前期間を観測済み。 */
    bool testerWarmupActive;

private:
    /**
     * バーと気配を確認した分析結果について、判定回数を一度だけ確定する。
     */
    void finalizeEntry(const datetime fromBarTime, H1EaStrategySnapshot &fromSnapshot) {
        int previousCount = this.entryState.getCount(fromSnapshot.signalReferenceTime, fromSnapshot.signalSide);
        if (!this.strategy.evaluate(previousCount, fromSnapshot)) {
            this.logger.error("H1EaController.evaluateEntry", this.strategy.getLastError());
            return;
        }

        H1EaDecisionEntity decision;
        this.buildDecision(fromSnapshot, decision);
        if (decision.isJudgeMatched && !this.entryState.recordCount(
                decision.signalReferenceTime, decision.signalSide, decision.signalCount)) {
            this.auditStateLost = true;
            decision.reasonCode = "AUDIT_STATE_LOST";
        }
        this.entryState.finalize(fromBarTime);

        if (decision.isStrategyEntry) {
            this.applyEntrySafety(fromSnapshot, decision);
        }

        this.submitDecision(decision);
    }

    /**
     * 監査用ハッシュ確定後に保存と送信を行い、失敗はSKIPとして保留する。
     */
    void submitDecision(H1EaDecisionEntity &fromDecision) {
        if (!H1EaDecisionBuilder::seal(fromDecision, this.config.digits)) {
            this.auditStateLost = true;
            fromDecision.decision = "SKIP";
            fromDecision.reasonCode = "SNAPSHOT_HASH_UNAVAILABLE";
            this.enqueueDecision(fromDecision);
            return;
        }

        if (fromDecision.decision != "SKIP") {
            H1EaTradeEntity trade;
            H1EaTradeEventEntity event;
            this.executor.prepareEntry(fromDecision, trade, event);

            if (EaEntrySubmission::savePrepared(this.run.id, fromDecision, this.persistence,
                    this.executor, trade, event)) {
                this.logDecision(fromDecision);
                return;
            }

            fromDecision.decision = "SKIP";
            fromDecision.reasonCode = "DB_UNAVAILABLE";
            this.databaseReady = false;
        }

        this.enqueueDecision(fromDecision);
        this.flushDecisions();
    }

    /**
     * 分析不能時にも使える未判定行の共通項目を設定する。
     */
    void initializeDecision(H1EaDecisionEntity &fromDecision, const datetime fromBar) {
        EaDecisionMapper::initializeFields(fromDecision, this.run.id, this.config);
        fromDecision.h1BarTime = fromBar;
        if (this.config.indicator.enabled) {
            fromDecision.h1DirectionAlignmentMode = "H1_DIRECTION_ALIGNMENT_D1_TO_H1";

            return;
        }

        fromDecision.h1DirectionAlignmentMode =
            "H1_DIRECTION_ALIGNMENT_"
            + getH1DirectionAlignmentModeText(
                Mtf3In3H1Policy::getDirectionAlignmentMode()
            );
    }

    /**
     * 戦略診断値とEA発注可否を混同せずEntityへ移す。
     */
    void buildDecision(H1EaStrategySnapshot &fromSnapshot, H1EaDecisionEntity &fromDecision) {
        this.initializeDecision(fromDecision, fromSnapshot.h1BarTime);
        EaDecisionMapper::applySignal(fromDecision, fromSnapshot, this.config, PERIOD_H1, fromDecision.h1BarTime);

        if (this.config.indicator.enabled) {
            fromDecision.indicatorSnapshotText = fromSnapshot.analysisSnapshotText;
        }

        fromDecision.mn1Direction = fromSnapshot.mn1Direction;
        fromDecision.w1Direction = fromSnapshot.w1Direction;
        fromDecision.d1Direction = fromSnapshot.d1Direction;
        fromDecision.h4Direction = fromSnapshot.h4Direction;
        fromDecision.h1Direction = fromSnapshot.h1Direction;
        fromDecision.h1WaveDirection = fromSnapshot.h1WaveDirection;
        fromDecision.h1ElliotLabel = fromSnapshot.h1ElliotLabel;
        fromDecision.h4ElliotLabel = fromSnapshot.h4ElliotLabel;
        fromDecision.isH1WaveAccepted = fromSnapshot.isH1WaveAccepted && fromSnapshot.isEntryEvaluated;
        fromDecision.isH4WaveAccepted = fromSnapshot.isH4WaveAccepted && fromSnapshot.isEntryEvaluated;
        fromDecision.h1GmmaTrendCount = fromSnapshot.h1GmmaTrendCount;
        fromDecision.h1GmmaCrossCount = fromSnapshot.h1GmmaCrossCount;
        fromDecision.h1Ema200Direction = fromSnapshot.h1Ema200Direction;
        fromDecision.h4Ema200Direction = fromSnapshot.h4Ema200Direction;
        fromDecision.w1Ema200Direction = fromSnapshot.w1Ema200Direction;
        fromDecision.d1Ema200Direction = fromSnapshot.d1Ema200Direction;
        fromDecision.isEma200ConfirmationPassed = fromSnapshot.isEma200ConfirmationPassed;
        fromDecision.hasEma200ConfirmationDiagnostics = true;
        fromDecision.isH1DirectionAlignmentPassed = fromSnapshot.isH1DirectionAlignmentPassed;
    }

    /**
     * 初回消費後にだけ保有制限・DB・ロット・初期SLを確認する。
     */
    void applyEntrySafety(H1EaStrategySnapshot &fromSnapshot, H1EaDecisionEntity &fromDecision) {
        bool storageReady = !this.leaseLost && this.databaseReady && ArraySize(this.decisionQueue) == 0
            && this.executorInitialized;
        if (!EaEntrySafety::checkStorage(this.executor, fromDecision, this.auditStateLost, storageReady)) {
            return;
        }

        if (iTime(this.config.symbolName, PERIOD_H1, 0) != fromSnapshot.h1BarTime) {
            fromDecision.reasonCode = "ANALYSIS_BAR_CHANGED";
            return;
        }

        MqlTick marketTick;
        if (!EaEntrySafety::prepareOrder(this.config, this.executor, fromSnapshot.h1BarTime, fromDecision, marketTick)) {
            return;
        }

        H1EaInitialStopLossResult stopLoss;
        H1EaInitialStopLossDecision initialStopLossDecision;
        initialStopLossDecision.evaluate(fromSnapshot.isBuy, fromSnapshot.signalReferencePrice,
            fromSnapshot.signalReferenceIsHigh, marketTick.bid, marketTick.ask,
            this.config.pipSize, this.config.tickSize, this.config.pointSize,
            SymbolInfoInteger(this.config.symbolName, SYMBOL_TRADE_STOPS_LEVEL),
            this.config.maxInitialStopLossPips, stopLoss);

        EaEntrySafety::applyResult(fromDecision, fromSnapshot.signalSide, stopLoss);
    }

    /**
     * 確定値を最大256件まで保持する。復旧後の注文へ変換しない。
     */
    void enqueueDecision(H1EaDecisionEntity &fromDecision) {
        fromDecision.decision = "SKIP";
        bool sealedDecision = H1EaDecisionBuilder::seal(fromDecision, this.config.digits);
        if (!EaDecisionQueue::appendSealed(this.decisionQueue, fromDecision, sealedDecision, this.auditStateLost)) {
            this.logger.error("H1EaController.enqueueDecision", "AUDIT_STATE_LOST QUEUE_OVERFLOW H1="
                + IntegerToString(fromDecision.h1BarTime) + " hash=" + fromDecision.snapshotHash);
            return;
        }

        this.logDecision(fromDecision);
    }

    /**
     * DB停止中にも最初に確定した判定と識別値を残す。
     */
    void logDecision(H1EaDecisionEntity &fromDecision) {
        this.logger.info("H1EaController.evaluateEntry",
            EaDecisionAudit::formatBarLog("H1", fromDecision.h1BarTime, fromDecision));
    }
};

#endif
