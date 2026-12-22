//+------------------------------------------------------------------+
//|                                              EaIntradayEntry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAINTRADAYENTRY_MQH
#define MSTNGEACOMMON_RUNTIME_EAINTRADAYENTRY_MQH

#include <MstngEaCommon\Runtime\EaDecisionAudit.mqh>
#include <MstngEaCommon\Runtime\EaDecisionMapper.mqh>
#include <MstngEaCommon\Runtime\EaDecisionQueue.mqh>
#include <MstngEaCommon\Runtime\EaEntrySafety.mqh>
#include <MstngEaCommon\Runtime\EaEntrySubmission.mqh>
#include <MstngEaCommon\Runtime\EaPersistenceLifecycle.mqh>

/**
 * M5・M15で分析結果を一度だけ確定し、監査記録の保存後に発注する。
 */
template<typename ConfigType, typename LoggerType, typename LockType, typename StoreType,
        typename RunType, typename DecisionType, typename PolicyType, typename StrategyType,
        typename SnapshotType, typename DecisionBuilder>
class EaIntradayEntry : public EaPersistenceLifecycle<ConfigType, LoggerType, LockType, StoreType,
        RunType, DecisionType, PolicyType> {
protected:
    /**
     * 期限切れの処理後に判定する。分析待ちのログ抑制は各Controllerが扱う。
     */
    void evaluateBar(const datetime fromBarTime, const double fromBufferPips, bool &fromWaiting) {
        SnapshotType snapshot;
        fromWaiting = false;
        if (!this.entryController.evaluate(fromBarTime, this.config.isTester, this.strategy,
                this.executor, snapshot, fromWaiting)) {
            return;
        }

        DecisionType decision;
        EaDecisionMapper::build(decision, snapshot, this.run.id, this.config, this.timeFrame);
        this.entryController.finalize(fromBarTime, decision, this.auditStateLost);

        if (decision.isStrategyEntry) {
            bool storageReady = !this.leaseLost && this.databaseReady && ArraySize(this.decisionQueue) == 0;
            EaEntrySafety::apply(this.config, this.executor, snapshot, decision,
                this.auditStateLost, storageReady, fromBufferPips);
        }

        if (!DecisionBuilder::seal(decision, this.config.digits, snapshot.analysisSnapshotText)) {
            this.auditStateLost = true;
            decision.reasonCode = "SNAPSHOT_HASH_UNAVAILABLE";
            this.enqueueDecision(decision, snapshot.analysisSnapshotText);
            return;
        }

        if (decision.decision != "SKIP") {
            if (EaEntrySubmission::saveAndSend(this.run.id, decision, this.persistence, this.executor)) {
                this.logDecision(decision);
                return;
            }

            decision.reasonCode = "DB_UNAVAILABLE";
            this.databaseReady = false;
        }

        this.enqueueDecision(decision, snapshot.analysisSnapshotText);
        this.flushDecisions();
    }

    /**
     * 初回の確定値を最大256件保持する。再保存から発注へ戻さない。
     */
    void enqueueDecision(DecisionType &fromDecision, const string fromDiagnostics) {
        fromDecision.decision = "SKIP";
        if (!DecisionBuilder::seal(fromDecision, this.config.digits, fromDiagnostics)) {
            this.auditStateLost = true;
        }

        if (!EaDecisionQueue::append(this.decisionQueue, fromDecision)) {
            this.auditStateLost = true;
            this.logger.error(this.controllerName + ".enqueueDecision", "AUDIT_STATE_LOST QUEUE_OVERFLOW");
            return;
        }

        this.logDecision(fromDecision);
    }

    /** 時間足ごとの分析と判定。 */
    StrategyType strategy;

private:
    /**
     * DB停止時にも確定値と監査hashを記録する。
     */
    void logDecision(DecisionType &fromDecision) {
        this.logger.info(this.controllerName + ".evaluateEntry", EaDecisionAudit::formatLog(TimeUtil::convertTimeFrameToString(this.timeFrame), fromDecision));
    }
};

#endif
