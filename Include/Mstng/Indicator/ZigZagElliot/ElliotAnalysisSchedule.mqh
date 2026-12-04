//+------------------------------------------------------------------+
//|                                  ElliotAnalysisSchedule.mqh       |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#ifndef MSTNG_ELLIOT_ANALYSIS_SCHEDULE_MQH
#define MSTNG_ELLIOT_ANALYSIS_SCHEDULE_MQH

/**
 * 分析の初回実行と時間足別の実行間隔を管理する。
 * 画面更新タイマーと独立し、成功・失敗によらず試行開始時刻を保持する。
 */
class ElliotAnalysisSchedule {
public:
    /**
     * 従来の初期間隔30秒で初期化する。
     */
    ElliotAnalysisSchedule() {
        this.reset(30);
    }

    /**
     * 初期間隔を設定し、前回試行と時間足設定を破棄する。
     */
    void reset(const int fromInitialSeconds) {
        this.intervalSeconds = fromInitialSeconds;
        this.initialized = false;
        this.lastAttemptTick = 0;
    }

    /**
     * 初回の通常Timer処理で時間足別の間隔を確定する。
     */
    void prepare(const ENUM_TIMEFRAMES fromTimeFrame) {
        if (this.initialized) {
            return;
        }

        this.intervalSeconds = 30;
        switch (fromTimeFrame) {
            case PERIOD_M15:
                this.intervalSeconds = 25;
                break;
            case PERIOD_M5:
                this.intervalSeconds = 20;
                break;
            case PERIOD_M1:
                this.intervalSeconds = 15;
                break;
        }

        this.initialized = true;
    }

    /**
     * 初回、または前回試行から設定間隔が経過した場合trueを返す。
     * 時刻差は従来と同じ符号なし計算を使う。
     */
    bool isDue(const ulong fromNowTick) {
        if (this.lastAttemptTick <= 0) {
            return true;
        }

        ulong elapsedMilliseconds = fromNowTick - this.lastAttemptTick;
        ulong intervalMilliseconds = (ulong)this.intervalSeconds * 1000;

        return elapsedMilliseconds >= intervalMilliseconds;
    }

    /**
     * 分析の成功待ちではなく、試行開始時点で次回の起点を更新する。
     */
    void recordAttempt(const ulong fromNowTick) {
        this.lastAttemptTick = fromNowTick;
    }

    /**
     * 診断と分析へ渡す実行間隔を返す。
     */
    int getIntervalSeconds() {
        return this.intervalSeconds;
    }

    /**
     * 診断へ渡す前回試行時刻を返す。
     */
    ulong getLastAttemptTick() {
        return this.lastAttemptTick;
    }

private:
    /** 現在の実行間隔秒。 */
    int intervalSeconds;

    /** 時間足別の間隔を確定済みの場合true。 */
    bool initialized;

    /** 前回試行開始の単調増加時刻。 */
    ulong lastAttemptTick;
};

#endif
