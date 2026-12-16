//+------------------------------------------------------------------+
//|                                 ZigZagElliotMonitorScanCycle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_SCAN_CYCLE_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_SCAN_CYCLE_MQH

/**
 * 監視巡回の位置・時間制限・分析件数を管理する。
 * 150msを目安に最大1周し、波動分析を試みた後は次の通貨から次回を再開する。
 */
class ZigZagElliotMonitorScanCycle {
public:
    /**
     * 巡回前の状態を設定する。
     */
    ZigZagElliotMonitorScanCycle() {
        this.reset();
    }

    /**
     * 対象切替・監視再開・終了時に、次の巡回を先頭から始める状態へ戻す。
     */
    void reset() {
        this.nextIndex = 0;
        this.total = 0;
        this.visitedCount = 0;
        this.startedTick = 0;
        this.analysisAttempted = false;
    }

    /**
     * 再開位置を保持し、今回の対象数と開始時刻を設定する。
     */
    void begin(const int fromTotal, const ulong fromStartedTick) {
        this.total = fromTotal;
        this.visitedCount = 0;
        this.startedTick = fromStartedTick;
        this.analysisAttempted = false;
    }

    /**
     * 次の対象位置を返し、評価の成否にかかわらず再開位置を進める。
     * 最初の1件は時間制限で除外せず、実行中の評価は中断しない。
     *
     * @return 続行する位置。対象なし・1周完了・時間切れ・分析後は-1。
     */
    int takeNext() {
        if (this.total <= 0 || this.visitedCount >= this.total || this.analysisAttempted) {
            return -1;
        }

        const ulong evaluationBudgetMs = 150;
        if (this.visitedCount > 0 && GetTickCount64() - this.startedTick >= evaluationBudgetMs) {
            return -1;
        }

        int index = this.nextIndex % this.total;
        this.nextIndex = (index + 1) % this.total;
        this.visitedCount++;

        return index;
    }

    /**
     * 受け付けた評価が波動分析を試みた場合、結果の成立・待機・失敗を問わず巡回を終える。
     */
    void finishEvaluation(const bool fromAnalysisAttempted) {
        if (fromAnalysisAttempted) {
            this.analysisAttempted = true;
        }
    }

private:
    /** 次に確認する通貨の位置。 */
    int nextIndex;

    /** 今回の巡回開始時の対象数。 */
    int total;

    /** 今回すでに取り出した対象数。スキップ・NULLも含む。 */
    int visitedCount;

    /** 今回の巡回開始時刻。 */
    ulong startedTick;

    /** 今回の巡回で波動分析を試みた場合true。 */
    bool analysisAttempted;
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_SCAN_CYCLE_MQH
