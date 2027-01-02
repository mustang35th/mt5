//+------------------------------------------------------------------+
//|                                       ElliotAnalysisSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_SCHEDULE_MQH
#define MSTNG_ELLIOT_ANALYSIS_SCHEDULE_MQH

#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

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
        this.reset(ZZE_DEFAULT_ANALYSIS_SECONDS);
    }

    /**
     * 初期間隔を設定し、前回試行と時間足設定を破棄する。
     */
    void reset(const int fromInitialSeconds) {
        this.intervalSeconds = fromInitialSeconds;
        this.initialized = false;
        this.lastAttemptTick = 0;
        this.lastM1Bar = 0;
        this.m1RetryPending = false;
        this.liveSlot = -1;
    }

    /**
     * 通常チャートを端末とChartIDから5秒中のいずれか1秒に割り当てる。
     * 端末のデータパスは初期化時の計算だけに使い、保持・出力しない。
     */
    void setLiveSlot(const string fromTerminalPath, const long fromChartId) {
        this.liveSlot = resolveLiveSlot(fromTerminalPath, fromChartId);
    }

    /**
     * 描画側にも分析と同じ担当秒を渡す。未設定時は-1。
     */
    int getLiveSlot() {
        return this.liveSlot;
    }

    /**
     * 分析と保存M5観測で基準にする通常チャートの担当秒を求める。
     */
    static int resolveLiveSlot(const string fromTerminalPath, const long fromChartId) {
        ulong mixed = (ulong)fromChartId % 1000003;
        int length = StringLen(fromTerminalPath);
        for (int i = 0; i < length; i++) {
            mixed = (mixed * 131 + (ulong)StringGetCharacter(fromTerminalPath, i)) % 1000003;
        }

        return (int)(mixed % ZZE_SLOT_SECONDS);
    }

    /**
     * 初回の通常Timer処理で時間足別の間隔を確定する。
     */
    void prepare(const ENUM_TIMEFRAMES fromTimeFrame) {
        if (this.initialized) {
            return;
        }

        this.intervalSeconds = ZZE_DEFAULT_ANALYSIS_SECONDS;
        switch (fromTimeFrame) {
            case PERIOD_M15:
                this.intervalSeconds = ZZE_M15_ANALYSIS_SECONDS;
                break;
            case PERIOD_M5:
                this.intervalSeconds = ZZE_M5_ANALYSIS_SECONDS;
                break;
            case PERIOD_M1:
                this.intervalSeconds = ZZE_M1_ANALYSIS_SECONDS;
                break;
        }

        this.initialized = true;
    }

    /**
     * 初回は即時、以降は前回試行時点の直近の担当枠を基準に次の期限を判定する。
     * 通常の分析間隔はすべて5秒の倍数。遅延後も過去の枠を連続実行しない。
     */
    bool isDue(const ulong fromNowTick) {
        if (this.lastAttemptTick == 0 || fromNowTick < this.lastAttemptTick) {
            return true;
        }

        return fromNowTick - this.lastAttemptTick >= this.getAttemptIntervalMilliseconds();
    }

    /**
     * M1の新しい足を最初に確認したときだけtrueを返す。順位・補正待ちでも同じ足を前倒ししない。
     */
    bool observeM1Bar(const datetime fromBar) {
        if (fromBar <= this.lastM1Bar) {
            return false;
        }

        this.lastM1Bar = fromBar;

        return true;
    }

    /**
     * 担当秒と再試行を反映した次回分析までの残り時間を返す。実行可能な場合は0。
     */
    ulong getRemainingMilliseconds(const ulong fromNowTick) {
        if (this.isDue(fromNowTick)) {
            return 0;
        }

        return this.getAttemptIntervalMilliseconds() - (fromNowTick - this.lastAttemptTick);
    }

    /**
     * 通常Timer入口での分析予定超過時間を返す。初回と時計逆行は比較できないため-1。
     * 担当秒とM1再試行を含む期限を参照するだけで、次回の予定は変更しない。
     */
    long getOverdueMilliseconds(const ulong fromNowTick) {
        if (this.lastAttemptTick == 0 || fromNowTick < this.lastAttemptTick) {
            return -1;
        }

        ulong elapsed = fromNowTick - this.lastAttemptTick;
        ulong interval = this.getAttemptIntervalMilliseconds();
        if (elapsed <= interval) {
            return 0;
        }

        return (long)(elapsed - interval);
    }

    /**
     * 分析の成功待ちではなく、試行開始時点で次回の起点を更新する。
     */
    void recordAttempt(const ulong fromNowTick) {
        this.lastAttemptTick = fromNowTick;
        this.m1RetryPending = false;
    }

    /**
     * M1・M5の順位・補正待ちが続いたときだけ、次の1回を短い間隔で再試行する。
     */
    void requestM1Retry() {
        this.m1RetryPending = true;
    }

    /**
     * 診断と分析へ渡す実行間隔を返す。
     */
    int getIntervalSeconds() {
        if (this.m1RetryPending) {
            return ZZE_M1_RETRY_SECONDS;
        }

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

    /** 通常の分析間隔より早くM1・M5の不足データを再確認する場合true。 */
    bool m1RetryPending;

    /** 前回試行開始の単調増加時刻。 */
    ulong lastAttemptTick;

    /** 価格更新または分析開始で確認した最新のM1足 */
    datetime lastM1Bar;

    /** 通常チャートの担当秒（0～4）。未設定・テスターは-1。 */
    int liveSlot;

    /**
     * 前回の試行開始から次回期限までの実際の間隔を判定と診断で共有する。
     */
    ulong getAttemptIntervalMilliseconds() {
        ulong intervalMilliseconds = (ulong)this.getIntervalSeconds() * 1000;
        // 再試行では担当秒への切り下げを行わず、前回試行からの最短間隔を守る。
        if (!this.m1RetryPending && this.liveSlot >= 0 && this.initialized) {
            // 同じPCの全端末で共通の単調時計を使い、実行の遅れを次回へ累積させない。
            ulong slotMilliseconds = (ulong)this.liveSlot * 1000;
            ulong windowMilliseconds = (ulong)ZZE_SLOT_SECONDS * 1000;
            ulong sinceSlot = (this.lastAttemptTick % windowMilliseconds + windowMilliseconds - slotMilliseconds)
                % windowMilliseconds;
            intervalMilliseconds -= sinceSlot;
        }

        return intervalMilliseconds;
    }
};

#endif
