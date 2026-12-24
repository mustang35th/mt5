//+------------------------------------------------------------------+
//|                                    ElliotChartRedrawSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH
#define MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH

#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotDisplayDeferralState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 同一のタイマー入口時刻で確定した画面変更と通常更新の実行予定。
 */
struct ElliotTimerTasks {
    /** 今回のタイマーで保留中の画面変更を反映する場合true。 */
    bool chartChangeDue;

    /** 通常の1秒周期の処理も実行する場合true。 */
    bool timerUpdateDue;
};

/**
 * 連続する画面変更を初回100ms、継続中300ms単位でまとめ、通常タイマー処理は1秒周期に保つ。
 * 先頭の画面変更時刻を維持し、連続スクロール中も描画を先延ばしにしない。
 */
class ElliotChartRedrawSchedule {
public:
    /**
     * 保留なしで初期化する。
     */
    ElliotChartRedrawSchedule() {
        this.reset(0);
    }

    /**
     * 保留と通常タイマーの基準時刻を初期化する。
     */
    void reset(const ulong fromNow) {
        this.pending = false;
        this.pendingSince = fromNow;
        this.lastRequest = fromNow;
        this.lastFlush = 0;
        this.lastTimerUpdate = fromNow;
        this.deferrals.reset();
    }

    /**
     * 前回保留した保存表示は次の更新で必ず実行する。
     */
    bool hasDeferredSaved() {
        return this.deferrals.hasDeferredSaved();
    }

    /**
     * 保存観測の定期確認を最大1回だけ保留する。画面操作の再配置は省略しない。
     */
    bool deferSavedDisplay(const bool fromChartChange, const bool fromSlow) {
        return this.deferrals.deferSavedDisplay(fromChartChange, fromSlow);
    }

    /**
     * 遅延で保存観測を保留した次の通常更新だけ、保存観測を補助表示より先に復帰させる。
     * 画面変更、再度の長い空白、既に補助表示を再開した場合は追加で待たせない。
     */
    bool resumeSavedFirst(const bool fromDelayed, const bool fromChartChange) {
        return this.deferrals.resumeSavedFirst(fromDelayed, fromChartChange);
    }

    /**
     * 日本時間軸と順位帯は通常の負荷超過時に1回保留する。遅延復帰の追加保留では状態を維持する。
     */
    bool deferAuxiliary(const bool fromSlow) {
        return this.deferrals.deferAuxiliary(fromSlow);
    }

    /**
     * 待機時の再描画のみを最大1回保留し、画面変更時と次回は実行可能に戻す。
     */
    bool deferIdleDisplay(const bool fromChartChange, const bool fromSlow) {
        return this.deferrals.deferIdleDisplay(fromChartChange || this.pending, fromSlow);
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
     * タイマーの両処理を同じ時刻で判定する。代替タイマーでは通常更新だけを実行する。
     * @return 画面変更または通常更新を実行する場合true。
     */
    bool resolveTimerTasks(const ulong fromNow, const bool fromBatching, ElliotTimerTasks &fromTasks) {
        fromTasks.timerUpdateDue = !fromBatching || this.takeTimerUpdate(fromNow);
        fromTasks.chartChangeDue = fromBatching && this.takeChartChange(fromNow);

        return fromTasks.timerUpdateDue || fromTasks.chartChangeDue;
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
    /** 通常タイマー間で引き継ぐ表示の保留状態。 */
    ElliotDisplayDeferralState deferrals;

    /** 画面変更の要求が保留中の場合true。 */
    bool pending;

    /** 今回まとめる先頭要求の時刻。 */
    ulong pendingSince;

    /** 最後の画面変更要求の時刻。 */
    ulong lastRequest;

    /** 前回描画を取り出した時刻。未実行時は0。 */
    ulong lastFlush;

    /** 通常タイマーを処理した最後の1秒区間。 */
    ulong lastTimerUpdate;
};

#endif // MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH
