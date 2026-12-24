//+------------------------------------------------------------------+
//|                                   ElliotDisplayDeferralState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_DISPLAY_DEFERRAL_STATE_MQH
#define MSTNG_ELLIOT_DISPLAY_DEFERRAL_STATE_MQH

/**
 * 通常タイマーをまたぐ表示の保留と遅延後の復帰順を管理する。
 */
class ElliotDisplayDeferralState {
public:
    /**
     * 表示の保留と優先復帰をすべて解除する。
     */
    void reset() {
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
        this.idleDeferred = !fromChartChange && fromSlow && !this.idleDeferred;

        return this.idleDeferred;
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
};

#endif // MSTNG_ELLIOT_DISPLAY_DEFERRAL_STATE_MQH
