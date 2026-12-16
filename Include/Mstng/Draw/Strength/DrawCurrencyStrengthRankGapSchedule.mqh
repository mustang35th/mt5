//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthRankGapSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_SCHEDULE_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_SCHEDULE_MQH

/**
 * 画面変更の連続要求を100ms単位にまとめ、無操作時は10秒ごとに表示を確認する。
 * 最初の要求時刻を保持するため、連続スクロール中も描画が先延ばしにならない。
 */
class DrawCurrencyStrengthRankGapSchedule {
public:
    /**
     * 保留なしで初期化する。
     */
    DrawCurrencyStrengthRankGapSchedule() {
        this.reset(0);
    }

    /**
     * 保留要求と定期確認の基準時刻を初期化する。
     */
    void reset(const ulong fromNow) {
        this.pending = false;
        this.pendingSince = fromNow;
        this.lastCheck = fromNow;
    }

    /**
     * 画面変更を予約する。連続要求では先頭の時刻を維持する。
     */
    void request(const ulong fromNow) {
        if (!this.pending || fromNow < this.pendingSince) {
            this.pendingSince = fromNow;
        }

        this.pending = true;
    }

    /**
     * ティック側の描画をまとめる要求が保留中か返す。
     */
    bool isPending() {
        return this.pending;
    }

    /**
     * 期限に達した要求を一度だけ取り出す。時計の巻戻り時も表示を再確認する。
     */
    bool takeDue(const ulong fromNow) {
        if (this.pending) {
            if (fromNow >= this.pendingSince && fromNow - this.pendingSince < 100) {
                return false;
            }
        } else if (fromNow >= this.lastCheck && fromNow - this.lastCheck < 10000) {
            return false;
        }

        this.reset(fromNow);

        return true;
    }

private:
    /** 画面変更の描画要求が保留中の場合true。 */
    bool pending;

    /** 今回まとめる要求の先頭時刻。 */
    ulong pendingSince;

    /** 最後に画面全体の確認を行った時刻。 */
    ulong lastCheck;
};

#endif
