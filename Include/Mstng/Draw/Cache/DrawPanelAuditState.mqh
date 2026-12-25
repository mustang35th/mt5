//+------------------------------------------------------------------+
//|                                          DrawPanelAuditState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_PANEL_AUDIT_STATE_MQH
#define MSTNG_DRAW_PANEL_AUDIT_STATE_MQH

/**
 * 同じパネルの定期確認を中断した要素から再開する。
 * 新規作成・欠落時の復旧と、時間予算の判定は呼び出し元が行う。
 */
class DrawPanelAuditState {
public:
    /**
     * 世代変更や解放時は前回の位置を引き継がない。
     */
    void reset() {
        this.resumeIndex = -1;
        this.stopped = false;
    }

    /**
     * 前回の保留位置を維持したまま今回の巡回を開始する。
     */
    void begin() {
        this.stopped = false;
    }

    /**
     * 描画順が変わっても保留した要素で再開する。確認期限や復旧の判定より先に呼ぶ。
     * @return 既存要素の定期確認を見送る場合true。
     */
    bool shouldSkip(const int fromIndex) {
        if (!this.stopped && this.resumeIndex == fromIndex) {
            this.resumeIndex = -1;
        }

        return this.stopped || this.resumeIndex >= 0;
    }

    /**
     * 最初に時間上限に達した要素を次回の開始位置とする。
     */
    void defer(const int fromIndex) {
        this.resumeIndex = fromIndex;
        this.stopped = true;
    }

    /**
     * 保留先が消滅した場合や配列を詰め直す場合は、次回は先頭から確認する。
     */
    void finish(const bool fromCompacted) {
        if (!this.stopped || fromCompacted) {
            this.resumeIndex = -1;
        }
    }

private:
    /** 最初に保留した要素の添字。-1は先頭から確認する。 */
    int resumeIndex;

    /** 今回の定期確認を打ち切った場合true。 */
    bool stopped;
};

#endif // MSTNG_DRAW_PANEL_AUDIT_STATE_MQH
