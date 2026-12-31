//+------------------------------------------------------------------+
//|                                    ElliotChartChangeSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH
#define MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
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
        this.recoveryStart = 0;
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
            this.recoveryStart = 0;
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
     * 前面では連続操作中は3周期ごとに描画し、背面の描画開始だけを最大3周期ずらす。
     */
    bool takeChartChange(const ulong fromNow) {
        if (!this.pending) {
            return false;
        }

        // 最初の要求からの待ち時間を端末・チャート別に分散し、連続通知でも期限は延ばさない。
        ulong delay = (ulong)ZZE_CHART_CHANGE_MS;
        if (DrawChartActivity::behind() || DrawChartActivity::minimized()) {
            ulong group = (DrawSyncPolicy::getDisplayShift() / 1000) % 4;
            ulong offset = group * (ulong)ZZE_CHART_CHANGE_MS;
            delay += offset;

            // 長い停止で全枠が期限切れになった時だけ、復帰時刻から一度だけ分散し直す。
            if (offset > 0 && fromNow >= this.pendingSince
                    && fromNow - this.pendingSince >= (ulong)ZZE_CALCULATE_FALLBACK_MS) {
                if (this.recoveryStart == 0) {
                    this.recoveryStart = fromNow;
                    DrawWorkload::recordCheck(recoveryDrawWait);
                }

                if (fromNow >= this.recoveryStart && fromNow - this.recoveryStart < offset) {
                    return false;
                }
            }
        }

        if (fromNow >= this.pendingSince && fromNow - this.pendingSince < delay) {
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

    /** 停止から復帰した時刻。連続した変更要求では延長しない。 */
    ulong recoveryStart;

    /** 最後の画面変更要求の時刻。 */
    ulong lastRequest;

    /** 前回描画を取り出した時刻。未実行時は0。 */
    ulong lastFlush;
};

#endif // MSTNG_ELLIOT_CHART_CHANGE_SCHEDULE_MQH
