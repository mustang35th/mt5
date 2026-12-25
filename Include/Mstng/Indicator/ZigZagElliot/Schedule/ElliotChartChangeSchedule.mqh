//+------------------------------------------------------------------+
//|                                    ElliotChartChangeSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH
#define MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH

#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 画面変更だけをまとめ、連続操作中の描画と停止後の最終描画を予約する。
 */
class ElliotChartChangeSchedule {
public:
    /**
     * 保留中の要求と前回描画の時刻を初期化する。
     */
    void reset(const ulong fromNow) {
        this.pending = false;
        this.pendingSince = fromNow;
        this.lastRequest = fromNow;
        this.lastFlush = 0;
    }

    /**
     * 最新の表示範囲で描画する要求を予約する。
     */
    void request(const ulong fromNow) {
        if (fromNow < this.lastRequest || fromNow < this.lastFlush) {
            this.lastFlush = 0;
            this.pending = false;
        }

        if (!this.pending) {
            this.pendingSince = fromNow;
        }

        this.lastRequest = fromNow;
        this.pending = true;
    }

    /**
     * 画面変更の描画待ちがある場合trueを返す。
     */
    bool isPending() {
        return this.pending;
    }

    /**
     * 連続操作中は3周期ごと、操作停止後は最後の要求から1周期で描画する。
     */
    bool takeChartChange(const ulong fromNow) {
        if (!this.pending) {
            return false;
        }

        if (fromNow >= this.pendingSince && fromNow - this.pendingSince < (ulong)ZZE_CHART_CHANGE_MS) {
            return false;
        }

        // 操作が続く間だけ描画を間引く。時刻の巻き戻りでは待たない。
        if (this.lastFlush > 0 && fromNow >= this.lastFlush && fromNow >= this.lastRequest
            && fromNow - this.lastFlush < 3 * (ulong)ZZE_CHART_CHANGE_MS
            && fromNow - this.lastRequest < (ulong)ZZE_CHART_CHANGE_MS) {
            return false;
        }

        this.lastFlush = fromNow;
        this.pending = false;

        return true;
    }

private:
    /** 画面変更の要求が保留中の場合true。 */
    bool pending;

    /** 今回まとめる先頭要求の時刻。 */
    ulong pendingSince;

    /** 最後の画面変更要求の時刻。 */
    ulong lastRequest;

    /** 前回描画を取り出した時刻。未実行時は0。 */
    ulong lastFlush;
};

#endif // MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH
