//+------------------------------------------------------------------+
//|                                    ElliotChartRedrawSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH
#define MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH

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
 * 連続する画面変更を100ms単位でまとめ、通常タイマー処理は1秒周期に保つ。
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
        this.lastTimerUpdate = fromNow;
        this.savedDeferred = false;
        this.auxiliaryDeferred = false;
        this.idleDeferred = false;
        this.recoveryPending = false;
    }

    /**
     * 前回保留した保存表示は次の更新で必ず実行する。
     */
    bool hasDeferredSaved() {
        return this.savedDeferred;
    }

    /**
     * 保存観測の定期確認を最大1回だけ保留する。画面操作の再配置は省略しない。
     */
    bool deferSavedDisplay(const bool fromChartChange, const bool fromSlow) {
        this.savedDeferred = !fromChartChange && fromSlow && !this.savedDeferred;

        return this.savedDeferred;
    }

    /**
     * 遅延で保存観測を保留した次の通常更新だけ、保存観測を補助表示より先に復帰させる。
     * 画面変更、再度の長い空白、既に補助表示を再開した場合は追加で待たせない。
     */
    bool resumeSavedFirst(const bool fromDelayed, const bool fromChartChange) {
        bool resume = this.recoveryPending && this.auxiliaryDeferred && !fromDelayed && !fromChartChange;
        this.recoveryPending = fromDelayed && this.savedDeferred;

        return resume;
    }

    /**
     * 日本時間軸と順位帯は通常の負荷超過時に1回保留する。遅延復帰の追加保留では状態を維持する。
     */
    bool deferAuxiliary(const bool fromSlow) {
        this.auxiliaryDeferred = fromSlow && !this.auxiliaryDeferred;

        return this.auxiliaryDeferred;
    }

    /**
     * 待機時の再描画のみを最大1回保留し、画面変更時と次回は実行可能に戻す。
     */
    bool deferIdleDisplay(const bool fromChartChange, const bool fromSlow) {
        this.idleDeferred = !fromChartChange && !this.pending && fromSlow && !this.idleDeferred;

        return this.idleDeferred;
    }

    /**
     * 最新の表示範囲で描画する要求を予約する。
     */
    void request(const ulong fromNow) {
        if (!this.pending || fromNow < this.pendingSince) {
            this.pendingSince = fromNow;
        }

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
     * 先頭要求から100ms経過した描画を一度だけ取り出す。
     */
    bool takeChartChange(const ulong fromNow) {
        if (!this.pending) {
            return false;
        }
        if (fromNow >= this.pendingSince && fromNow - this.pendingSince < (ulong)ZZE_CHART_CHANGE_MS) {
            return false;
        }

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
    /** 前回の通常更新で保存観測を保留した場合true。 */
    bool savedDeferred;

    /** 長い空白の直後に保存観測を保留している場合true。 */
    bool recoveryPending;

    /** 前回の通常更新で日本時間軸と順位帯を保留した場合true。 */
    bool auxiliaryDeferred;

    /** 前回の通常タイマーで待機時の描画を保留した場合true。 */
    bool idleDeferred;

    /** 画面変更の要求が保留中の場合true。 */
    bool pending;

    /** 今回まとめる先頭要求の時刻。 */
    ulong pendingSince;

    /** 通常タイマーを処理した最後の1秒区間。 */
    ulong lastTimerUpdate;
};

#endif // MSTNG_ELLIOT_CHART_REDRAW_SCHEDULE_MQH
