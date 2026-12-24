//+------------------------------------------------------------------+
//|                                            EaEntryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAENTRYCONTROLLER_MQH
#define MSTNGEACOMMON_RUNTIME_EAENTRYCONTROLLER_MQH

#include <MstngEaCommon\Runtime\EaEntryState.mqh>

/**
 * M5・M15の判定回数と対象バーを管理する。確定前に気配が変わった場合は回数を消費しない。
 */
template<typename Decision>
class EaEntryController {
public:
    /**
     * 復元前の未観測状態で開始する。
     */
    EaEntryController() {
        this.countsRestored = false;
        this.analysisRetryBar = 0;
        this.nextAnalysisRetryTime = 0;
        this.lastAnalysisErrorBar = 0;
        this.lastAnalysisError = "";
    }

    /**
     * 初回接続で回数と現在バーの確定状態を復元する。復元後の再接続では上書きしない。
     */
    template<typename Persistence, typename Config>
    bool restore(Persistence &fromPersistence, const Config &fromConfig,
            const ENUM_TIMEFRAMES fromPeriod, bool &fromAuditStateLost) {
        if (this.countsRestored) {
            return true;
        }

        long referenceTimes[];
        string sides[];
        int counts[];
        bool hasGap = false;
        if (!fromPersistence.loadSignalCounts(fromConfig.contextKey, referenceTimes, sides, counts)
                || !this.entryState.restore(referenceTimes, sides, counts)
                || !fromPersistence.hasAuditGap(fromConfig.contextKey, hasGap)) {
            return false;
        }

        fromAuditStateLost = hasGap;

        datetime currentBar = iTime(fromConfig.symbolName, fromPeriod, 0);
        if (currentBar <= 0) {
            return false;
        }

        Decision savedDecision;
        bool found = false;
        if (!fromPersistence.loadDecision(fromConfig.contextKey, currentBar, savedDecision, found)
                || currentBar != iTime(fromConfig.symbolName, fromPeriod, 0)) {
            return false;
        }

        if (found) {
            this.entryState.finalize(currentBar);
        }

        this.countsRestored = true;

        return true;
    }

    /**
     * 判定回数と現在バーの復元が完了したか返す。
     */
    bool isRestored() const { return this.countsRestored; }

    /**
     * 全通貨巡回で確定済みの足を再選択しない。
     */
    bool isFinalized(const datetime fromBar) const {
        return this.entryState.isFinalized(fromBar);
    }

    /**
     * 新しいバーを観測し、未確定のまま終了したバーを返す。
     */
    datetime observe(const datetime fromBar) {
        return this.entryState.observe(fromBar);
    }

    /**
     * 再試行時刻と補正前後のバー・気配を確認し、戦略の確定候補を取得する。
     * @param fromWaiting 戦略の分析または評価に失敗し、待機ログが必要な場合true。
     * @return 判定を確定できる場合true。
     */
    template<typename Strategy, typename Executor, typename Snapshot>
    bool evaluate(const datetime fromBar, const bool fromIsTester, Strategy &fromStrategy,
            Executor &fromExecutor, Snapshot &fromSnapshot, bool &fromWaiting) {
        fromWaiting = false;
        if (this.entryState.isFinalized(fromBar)
                || (fromIsTester && this.analysisRetryBar == fromBar
                    && TimeCurrent() < this.nextAnalysisRetryTime)) {
            return false;
        }

        this.analysisRetryBar = 0;
        this.nextAnalysisRetryTime = 0;
        if (!fromStrategy.analyze(fromSnapshot)) {
            if (fromIsTester) {
                this.analysisRetryBar = fromBar;
                this.nextAnalysisRetryTime = TimeCurrent() + 1;
            }

            fromWaiting = true;

            return false;
        }

        if (fromSnapshot.barTime != fromBar || !fromExecutor.hasCurrentEntryQuote(fromBar)) {
            return false;
        }

        this.lastAnalysisError = "";
        int previousCount = this.entryState.getCount(fromSnapshot.signalReferenceTime, fromSnapshot.signalSide);
        if (!fromStrategy.evaluate(previousCount, fromSnapshot)) {
            fromWaiting = true;

            return false;
        }

        // 方向補正中にバーや気配が変わった場合も、保存回数を消費しない。
        return fromSnapshot.barTime == fromBar && fromExecutor.hasCurrentEntryQuote(fromBar);
    }

    /**
     * 発注前の安全確認に先立って、初回の判定回数とバーを確定する。
     */
    void finalize(const datetime fromBar, Decision &fromDecision, bool &fromAuditStateLost) {
        if (fromDecision.isJudgeMatched && !this.entryState.recordCount(
                fromDecision.signalReferenceTime, fromDecision.signalSide, fromDecision.signalCount)) {
            fromAuditStateLost = true;
            fromDecision.reasonCode = "AUDIT_STATE_LOST";
        }

        this.entryState.finalize(fromBar);
    }

    /**
     * 指定バーの最後の分析失敗理由と一致するか返す。
     */
    bool hasAnalysisError(const datetime fromBar, const string fromReason) const {
        return fromReason == this.lastAnalysisError && fromBar == this.lastAnalysisErrorBar;
    }

    /**
     * 同一バーの同じ待機理由は初回だけログ対象にする。
     */
    bool recordAnalysisWait(const datetime fromBar, const string fromReason) {
        if (this.hasAnalysisError(fromBar, fromReason)) {
            return false;
        }

        this.lastAnalysisError = fromReason;
        this.lastAnalysisErrorBar = fromBar;

        return true;
    }

private:
    /** 判定済みバーとシグナルごとの回数。 */
    EaEntryState entryState;

    /** 起動時の回数と判定済みバーの復元完了状態。 */
    bool countsRestored;

    /** Testerで分析を再試行するバー。 */
    datetime analysisRetryBar;

    /** Tester分析の最短再試行時刻。 */
    datetime nextAnalysisRetryTime;

    /** 重複分析エラーログを抑制するバー。 */
    datetime lastAnalysisErrorBar;

    /** 最後の分析エラー。 */
    string lastAnalysisError;
};

#endif
