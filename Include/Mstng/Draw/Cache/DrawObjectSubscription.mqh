//+------------------------------------------------------------------+
//|                                       DrawObjectSubscription.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_SUBSCRIPTION_MQH
#define MSTNG_DRAW_OBJECT_SUBSCRIPTION_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 削除通知の設定受付と、チャートで実際に有効な状態を区別する。
 */
class DrawObjectSubscription {
public:
    /**
     * 設定変更後は次の確認まで通知だけに依存しない。
     */
    void setEnabled(const bool fromEnabled) {
        this.requested = fromEnabled;
        this.verified = false;
        this.nextVerification = 0;
    }

    /**
     * 従来の分散巡回を使うチャートか判定する。
     */
    bool isRequested() {
        return this.requested;
    }

    /**
     * 今回の照合開始時の購読状態を返す。
     */
    bool isVerified() {
        return this.verified;
    }

    /**
     * 期限切れ・時計の巻戻り時は必ず再確認する。
     */
    bool canSkipAudit() {
        return this.verified && this.isCurrent(GetTickCount64());
    }

    /**
     * @return 購読が復活し、停止中の欠落を一巡して確認する必要がある場合true
     */
    bool refresh() {
        if (!this.requested) {
            return false;
        }

        ulong now = GetTickCount64();
        if (this.isCurrent(now)) {
            return false;
        }

        long enabled = 0;
        bool active = DrawSyncTiming::chartInteger(0, CHART_EVENT_OBJECT_DELETE, 0, enabled) && enabled != 0;
        bool resumed = active && !this.verified && this.nextVerification != 0;
        if (!active) {
            DrawWorkload::recordCheck(waveEventFallback);
        }

        this.verified = active;
        this.nextVerification = now + drawAuditSubscriptionMs;

        return resumed;
    }

private:
    /** チャートへの設定要求が受理された場合true。 */
    bool requested;

    /** 最後に削除通知が有効と確認できた場合true。 */
    bool verified;

    /** 次に設定を読み直す端末時刻（ミリ秒）。 */
    ulong nextVerification;

    /**
     * 前回の確認結果を再利用できる期間か判定する。
     */
    bool isCurrent(const ulong fromNow) {
        return fromNow < this.nextVerification && this.nextVerification - fromNow <= drawAuditSubscriptionMs;
    }
};

#endif // MSTNG_DRAW_OBJECT_SUBSCRIPTION_MQH
