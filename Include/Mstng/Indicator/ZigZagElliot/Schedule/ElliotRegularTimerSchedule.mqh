//+------------------------------------------------------------------+
//|                                   ElliotRegularTimerSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_REGULAR_TIMER_SCHEDULE_MQH
#define MSTNG_ELLIOT_REGULAR_TIMER_SCHEDULE_MQH

#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 通常タイマーが遅れた際の二重実行を防ぎ、開始時の周期を維持する。
 */
class ElliotRegularTimerSchedule {
public:
    /**
     * 通常更新の基準時刻を設定する。
     */
    void reset(const ulong fromNow) {
        this.lastTimerUpdate = fromNow;
    }

    /**
     * 通常タイマー処理の1秒区間を一度だけ取り出す。
     * 遅延した区間を連続実行せず、初期時刻からの周期を維持する。
     */
    bool takeTimerUpdate(const ulong fromNow) {
        if (fromNow < this.lastTimerUpdate) {
            this.lastTimerUpdate = fromNow;

            return true;
        }

        ulong elapsed = fromNow - this.lastTimerUpdate;
        ulong intervalMilliseconds = (ulong)ZZE_TIMER_SECONDS * 1000;
        if (elapsed < intervalMilliseconds) {
            return false;
        }

        this.lastTimerUpdate = fromNow - elapsed % intervalMilliseconds;

        return true;
    }

private:
    /** 通常タイマーを処理した最後の1秒区間。 */
    ulong lastTimerUpdate;
};

#endif // MSTNG_ELLIOT_REGULAR_TIMER_SCHEDULE_MQH
