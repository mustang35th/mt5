//+------------------------------------------------------------------+
//|                                        ElliotPanelIdleReturn.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_IDLE_RETURN_MQH
#define MSTNG_ELLIOT_PANEL_IDLE_RETURN_MQH

/**
 * 保存パネルの最終操作からの実経過時間を管理する。
 * 自動描画や市場時刻に依存せず、無操作期限だけを判定する。
 */
class ElliotPanelIdleReturn {
public:
    /**
     * 操作待ちで初期化する。
     */
    ElliotPanelIdleReturn() {
        this.reset();
    }

    /**
     * 現在表示・非表示・終了時に待機を解除する。
     */
    void reset() {
        this.active = false;
        this.lastInteractionTick = 0;
    }

    /**
     * 保存表示に対する操作があった時刻を記録する。
     */
    void recordInteraction(const ulong fromNowTick) {
        this.active = true;
        this.lastInteractionTick = fromNowTick;
    }

    /**
     * 指定秒数を経過した場合true。0以下は無効、単調時計の巻戻りは起算し直す。
     * 現在データ待ちでも期限を消費せず、復帰完了後に呼出側がresetする。
     */
    bool isDue(const ulong fromNowTick, const int fromSeconds) {
        if (!this.active || fromSeconds <= 0) {
            return false;
        }

        if (fromNowTick < this.lastInteractionTick) {
            this.lastInteractionTick = fromNowTick;

            return false;
        }

        return fromNowTick - this.lastInteractionTick >= (ulong)fromSeconds * 1000;
    }

private:
    /** 保存表示の操作を受け付けている場合true。 */
    bool active;

    /** 最終操作時の単調増加ミリ秒。 */
    ulong lastInteractionTick;
};

#endif
