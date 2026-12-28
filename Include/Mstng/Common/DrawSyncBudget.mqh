//+------------------------------------------------------------------+
//|                                               DrawSyncBudget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_BUDGET_MQH
#define MSTNG_DRAW_SYNC_BUDGET_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>

/**
 * 同期取得の単発遅延と、通常タイマー内の累積待ち時間を判定する。
 */
class DrawSyncBudget {
public:
    /**
     * 過去の遅延とタイマーの集計を破棄する。
     */
    void reset() {
        this.slowReadStarted = 0;
        this.setActive(false);
    }

    /**
     * タイマー更新の開始・終了時に累積待ち時間を区切る。
     */
    void setActive(const bool fromActive) {
        this.active = fromActive;
        this.waitUs = 0;
    }

    /**
     * 指定時刻以降に延期判定の対象となる同期取得があったか。
     */
    bool hasSlowReadSince(const ulong fromStarted) const {
        return this.slowReadStarted > 0 && this.slowReadStarted >= fromStarted;
    }

    /**
     * 単発の遅延は常に記録し、累積で初めて閾値を超えた場合だけtrueを返す。
     */
    bool observe(const ulong fromBefore, const ulong fromNow) {
        if (fromNow < fromBefore) {
            return false;
        }

        ulong elapsed = fromNow - fromBefore;
        bool alreadySlow = DrawSyncPolicy::isSlow(this.waitUs);
        if (this.active) {
            this.waitUs += elapsed;
        }

        bool cumulative = false;
        if (!DrawSyncPolicy::isSlow(elapsed)) {
            if (!this.active || alreadySlow || !DrawSyncPolicy::isSlow(this.waitUs)) {
                return false;
            }

            cumulative = true;
        }

        this.slowReadStarted = fromBefore;

        return cumulative;
    }

    /**
     * 初回の遅延判定後も、同じタイマー内の同期待ちを合算する。
     */
    bool reached(const ulong fromLimitUs) const {
        return this.active && this.waitUs >= fromLimitUs;
    }

private:
    /** タイマー内の同期取得を集計中か。 */
    bool active;

    /** 今回のタイマー内での累積待ち時間。 */
    ulong waitUs;

    /** 直近の遅延判定に該当した取得の開始時刻。 */
    ulong slowReadStarted;
};

#endif // MSTNG_DRAW_SYNC_BUDGET_MQH
