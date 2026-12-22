//+------------------------------------------------------------------+
//|                                           H1EaRuntimeMetrics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EARUNTIMEMETRICS_MQH
#define MSTNGH1EA_RUNTIME_H1EARUNTIMEMETRICS_MQH

#include <Mstng\Util\Util.mqh>
#include <MstngH1Ea\Runtime\H1EaClock.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Runtime\H1EaPreparationState.mqh>
#include <MstngH1Ea\Runtime\H1EaTextUtil.mqh>

/**
 * 全通貨のTimer・履歴準備・保護間隔を計測し、参照専用の監視情報から診断を記録する。
 */
class H1EaRuntimeMetrics {
public:
    /**
     * 登録済み銘柄数を取得する。
     */
    virtual int getSymbolCount() const = 0;

    /**
     * 銘柄別の履歴準備状態を読み取る。
     */
    virtual bool getPreparationState(const int fromIndex, H1EaPreparationState &fromState) = 0;

    /**
     * 記録時刻に限って全体の状態を読み取る。
     */
    virtual void getMonitorState(H1EaMonitorState &fromState) = 0;

protected:
    /**
     * 計測値だけを初期化する。売買状態・巡回位置には触れない。
     */
    void resetMonitorMetrics() {
        this.timerCount = 0;
        this.lastTimerMicros = 0;
        this.maxTimerMicros = 0;
        this.lastProtectionClock = 0;
        this.lastProtectionGapMs = 0;
        this.maxProtectionGapMs = 0;
        this.warmupCount = 0;
        this.lastWarmupMicros = 0;
        this.maxWarmupMicros = 0;
        this.nextMetricsLogTick = 0;
        this.lastWaitingMetricsLogDay = -1;
        this.lastHistorySummaryDay = -1;
    }

    /**
     * 全通貨を保護する巡回の開始間隔を記録する。単一通貨Tick補助は含めない。
     */
    void recordProtectionPass() {
        ulong now = H1EaClock::milliseconds();
        if (this.lastProtectionClock > 0 && now >= this.lastProtectionClock) {
            this.lastProtectionGapMs = now - this.lastProtectionClock;
            if (this.lastProtectionGapMs > this.maxProtectionGapMs) {
                this.maxProtectionGapMs = this.lastProtectionGapMs;
            }
        }
        this.lastProtectionClock = now;
    }

    /**
     * 1秒以上かかったTimer内の処理だけを、対象通貨とともに記録する。
     * 通常時は文字列整形・ログ出力をせず、診断用の市場・DB照会も行わない。
     *
     * @param fromSymbol 対象通貨。全体処理の場合はALL。
     * @param fromOperation 計測対象の処理名。
     * @param fromStarted 処理直前の実時計マイクロ秒。
     */
    void logSlowOperation(const string fromSymbol, const string fromOperation, const ulong fromStarted) {
        ulong elapsedMicros = GetMicrosecondCount() - fromStarted;
        if (elapsedMicros < 1000000) {
            return;
        }

        this.timerLogger.info("H1EaMultiSymbolController.logSlowOperation",
            "SLOW_OPERATION symbol=" + fromSymbol + " operation=" + fromOperation
            + " elapsedMs=" + DoubleToString((double)elapsedMicros / 1000.0, 2) + " thresholdMs=1000");
    }

    /**
     * Timerの本処理だけを実時計で計測し、低頻度でログへ残す。
     */
    void recordTimerDuration(const ulong fromStarted) {
        this.timerCount++;
        this.lastTimerMicros = GetMicrosecondCount() - fromStarted;
        if (this.lastTimerMicros > this.maxTimerMicros) {
            this.maxTimerMicros = this.lastTimerMicros;
        }

        this.logRuntimeMetrics(false);
        this.logHistoryWaitSummary();
    }

    /**
     * Tester内のサーバー日ごとに、取得済み履歴状態だけで28通貨の待機を1行に集約する。
     * 初回一括準備後、または通常巡回28イベント後に集計する。履歴取得や売買判定は行わない。
     */
    void logHistoryWaitSummary() {
        if (!Util::isStrategyTester() || (this.warmupCount == 0
                && this.timerCount < (ulong)this.getSymbolCount())) {
            return;
        }

        long currentDay = (long)TimeCurrent() / 86400;
        if (currentDay == this.lastHistorySummaryDay) {
            return;
        }

        this.lastHistorySummaryDay = currentDay;
        int readyCount = 0;
        int pendingCount = 0;
        int errorCount = 0;
        int missingCounts[5] = {0, 0, 0, 0, 0};
        for (int i = 0; i < this.getSymbolCount(); i++) {
            H1EaPreparationState state;
            this.getPreparationState(i, state);
            if (state.historyChecked && state.historyReady) {
                readyCount++;
            }
            if (!state.historyChecked) {
                pendingCount++;
            }
            if (state.status == "ERROR") {
                errorCount++;
            }
            for (int j = 0; j < ArraySize(missingCounts); j++) {
                if (state.historyChecked && (state.historyMissingMask & (1 << j)) != 0) {
                    missingCounts[j]++;
                }
            }
        }

        if (readyCount == this.getSymbolCount()) {
            return;
        }

        string message = "HISTORY_WAIT ready=" + IntegerToString(readyCount)
            + "/" + IntegerToString(this.getSymbolCount());
        string timeFrames[5] = {"MN1", "W1", "D1", "H4", "H1"};
        for (int i = 0; i < ArraySize(missingCounts); i++) {
            if (missingCounts[i] > 0) {
                message += " " + timeFrames[i] + "不足=" + IntegerToString(missingCounts[i]);
            }
        }

        if (pendingCount > 0) {
            message += " pending=" + IntegerToString(pendingCount);
        }
        if (errorCount > 0) {
            message += " error=" + IntegerToString(errorCount);
        }

        this.timerLogger.info(this.logSource(__FUNCTION__), message);
    }

    /**
     * LIVEは最短1分、Testerはテスト内1時間で状態を確認する。
     * Testerの全通貨準備中・管理取引なしでは日次出力に抑える。終了時は必ず残す。
     */
    void logRuntimeMetrics(const bool fromForce) {
        ulong now = H1EaClock::milliseconds();
        if (!fromForce && now < this.nextMetricsLogTick) {
            return;
        }

        this.nextMetricsLogTick = now + 60000;
        if (Util::isStrategyTester()) {
            this.nextMetricsLogTick = now + 3600000;
        }

        H1EaMonitorState state;
        this.getMonitorState(state);
        if (Util::isStrategyTester() && state.symbolCount > 0
                && state.preparingCount == state.symbolCount && state.activeTradeCount == 0) {
            long currentDay = (long)state.serverTime / 86400;
            if (!fromForce && currentDay == this.lastWaitingMetricsLogDay) {
                return;
            }

            this.lastWaitingMetricsLogDay = currentDay;
        }

        this.timerLogger.info(this.logSource(__FUNCTION__), "METRICS symbols=" + IntegerToString(state.symbolCount)
            + " historyReady=" + IntegerToString(state.historyReadyCount)
            + " watch=" + IntegerToString(state.watchingCount) + " preparing=" + IntegerToString(state.preparingCount)
            + " stopped=" + IntegerToString(state.stoppedCount) + " managedTrades=" + IntegerToString(state.activeTradeCount)
            + " timerCount=" + H1EaTextUtil::ticket(state.timerCount)
            + " timerMs=" + DoubleToString((double)state.lastTimerMicros / 1000.0, 2)
            + " timerMaxMs=" + DoubleToString((double)state.maxTimerMicros / 1000.0, 2)
            + " warmupCount=" + H1EaTextUtil::ticket(state.warmupCount)
            + " warmupMs=" + DoubleToString((double)state.lastWarmupMicros / 1000.0, 2)
            + " warmupMaxMs=" + DoubleToString((double)state.maxWarmupMicros / 1000.0, 2)
            + " analysisCount=" + H1EaTextUtil::ticket(state.analysisCount)
            + " analysisMs=" + DoubleToString((double)state.lastAnalysisMicros / 1000.0, 2)
            + " analysisMaxMs=" + DoubleToString((double)state.maxAnalysisMicros / 1000.0, 2)
            + " protectionGapMs=" + H1EaTextUtil::ticket(state.lastProtectionGapMs)
            + " protectionMaxGapMs=" + H1EaTextUtil::ticket(state.maxProtectionGapMs)
            + " memoryMb=" + IntegerToString(state.memoryMb));
    }

    /**
     * 通常Timerを止めている間の履歴準備時間を集計する。
     */
    void recordWarmupDuration(const ulong fromStarted) {
        this.warmupCount++;
        this.lastWarmupMicros = GetMicrosecondCount() - fromStarted;
        if (this.lastWarmupMicros > this.maxWarmupMicros) {
            this.maxWarmupMicros = this.lastWarmupMicros;
        }

        this.logRuntimeMetrics(false);
        this.logHistoryWaitSummary();
    }

    /** 表示・ログ専用のTimer処理回数。 */
    ulong timerCount;

    /** 直近のTimer実時間。 */
    ulong lastTimerMicros;

    /** 起動後の最大Timer実時間。 */
    ulong maxTimerMicros;

    /** 前回の通常保護巡回開始時計。高速準備では0へ戻す。 */
    ulong lastProtectionClock;

    /** 直近の全通貨保護巡回間隔。 */
    ulong lastProtectionGapMs;

    /** 起動後の最大保護巡回間隔。 */
    ulong maxProtectionGapMs;

    /** 待機中の28通貨一括準備回数。初回のTimer経由も含み、Timer回数とは区別する。 */
    ulong warmupCount;

    /** 直近の28通貨準備実時間。 */
    ulong lastWarmupMicros;

    /** 最大の28通貨準備実時間。 */
    ulong maxWarmupMicros;

    /** 次の定期計測ログを出せる巡回時計。 */
    ulong nextMetricsLogTick;

    /** 待機中の計測ログを最後に出したTester内サーバー日。未出力は-1。 */
    long lastWaitingMetricsLogDay;

    /** 履歴待機の全体集約を最後に確認したTester内サーバー日。未確認は-1。 */
    long lastHistorySummaryDay;

    /** session UID単位に記録する親Timerの運用ログ。 */
    H1EaOperationLogger timerLogger;

private:
    /**
     * メソッド移動前の運用ログの出力元を維持する。
     */
    string logSource(const string fromMethod) const {
        string source = fromMethod;
        StringReplace(source, "H1EaRuntimeMetrics", "H1EaMultiSymbolController");

        return source;
    }
};

#endif
