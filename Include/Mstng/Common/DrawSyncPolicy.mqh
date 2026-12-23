//+------------------------------------------------------------------+
//|                                               DrawSyncPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_POLICY_MQH
#define MSTNG_DRAW_SYNC_POLICY_MQH

/**
 * 描画の同期取得と存在確認で共通の遅延基準・チャート別巡回枠を決める。
 * 単独の同期取得と巡回全体で測定した時間を、同じ単位で判定する。
 */
class DrawSyncPolicy {
public:
    /**
     * 同期取得または巡回全体が20ms以上かかった場合に後続の処理を分散する。
     */
    static bool isSlow(const ulong fromElapsedUs) {
        return fromElapsedUs >= 20000;
    }

    /**
     * 3秒に1回の時間軸の担当枠を、保存マーカーの巡回を休む枠と揃える。
     */
    static bool isAxisSlot(const ulong fromNow, const long fromChartId) {
        const ulong slots = 3;

        return (fromNow / 1000) % slots == (ulong)fromChartId % slots;
    }

    /**
     * 静止中は前回の確認から3秒以上空け、担当枠を逃しても5秒で再開する。
     */
    static bool isAxisDue(const ulong fromNow, const ulong fromPrevious, const long fromChartId) {
        if (fromPrevious == 0 || fromNow < fromPrevious) {
            return true;
        }

        ulong elapsed = fromNow - fromPrevious;

        return elapsed >= 5000 || (elapsed >= 3000 && isAxisSlot(fromNow, fromChartId));
    }
};

#endif // MSTNG_DRAW_SYNC_POLICY_MQH
