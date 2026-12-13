//+------------------------------------------------------------------+
//|                               ZigZagElliotAlertHistoryReview.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_REVIEW_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_REVIEW_MQH

#include <Mstng\Database\Service\ZigZagElliotAlertReviewStore.mqh>

/**
 * 選択アラートの確認状態・メモの下書きと保存値を分離して保持する。
 * 保存失敗時は下書きを保持し、次のアラートへの移動を許可しない。
 */
class ZigZagElliotAlertHistoryReview {
public:
    /** 読取成功後だけ編集可能。 */
    bool ready;

    /** 編集中の状態。0=未確認、1=確認済み、2=要確認。 */
    int status;

    /** 編集中の一行メモ。 */
    string note;

    /** メモ機能のエラー。保存分析の読取エラーとは分離する。 */
    string error;

    /**
     * 空の編集状態で初期化する。
     */
    ZigZagElliotAlertHistoryReview() {
        this.ready = false;
        this.status = 0;
        this.note = "";
        this.error = "";
        this.alertId = 0;
        this.runUid = "";
        this.revision = 0;
        this.savedStatus = 0;
        this.savedNote = "";
    }

    /**
     * 元DBと同じフォルダに、別名のメモDBを設定する。
     */
    void configure(const string fromFile, const bool fromCommon) {
        this.store.configure(fromFile, fromCommon);
    }

    /**
     * 選択先を読み込む。呼び出し側で先に保存すること。
     */
    void load(const string fromRunUid, const long fromAlertId) {
        this.runUid = fromRunUid;
        this.alertId = fromAlertId;
        this.ready = this.store.load(fromRunUid, fromAlertId, this.status, this.note, this.revision, this.error);
        if (this.ready) {
            this.savedStatus = this.status;
            this.savedNote = this.note;
        }
    }

    /**
     * 変更がある場合だけ保存する。失敗した下書きは破棄しない。
     */
    bool save() {
        if (!this.ready) {
            return true;
        }

        if (!this.isDirty()) {
            this.error = "";
            return true;
        }

        if (!this.store.save(this.runUid, this.alertId, this.status, this.note, this.revision, this.error)) {
            return false;
        }

        this.savedStatus = this.status;
        this.savedNote = this.note;

        return true;
    }

    /**
     * 保存値との差分が残っているか返す。
     */
    bool isDirty() {
        return this.ready && (this.status != this.savedStatus || this.note != this.savedNote);
    }

    /**
     * 現在の検索結果内で指定状態の次の一件を探す。末尾から先頭へ巡回する。
     */
    int next(const long &fromAlertIds[], const int fromSelectedIndex, const int fromStatus) {
        long ids[];
        int states[];
        if (!this.ready || !this.store.loadStates(this.runUid, ids, states, this.error)) {
            return -1;
        }

        return findNext(fromAlertIds, fromSelectedIndex, fromStatus, ids, states);
    }

    /**
     * 状態一覧にないIDは未確認とする。現在の一件は巡回候補に含めない。
     */
    static int findNext(const long &fromAlertIds[], const int fromSelectedIndex, const int fromStatus,
            const long &fromSavedIds[], const int &fromStates[]) {
        int total = ArraySize(fromAlertIds);
        if (total <= 1 || fromSelectedIndex < 0 || fromSelectedIndex >= total
                || ArraySize(fromSavedIds) != ArraySize(fromStates) || fromStatus < 0 || fromStatus > 2) {
            return -1;
        }

        for (int i = 1; i < total; i++) {
            int index = (fromSelectedIndex + i) % total;
            int state = 0;
            if (ArraySize(fromSavedIds) > 0) {
                int savedIndex = ArrayBsearch(fromSavedIds, fromAlertIds[index]);
                if (savedIndex >= 0 && fromSavedIds[savedIndex] == fromAlertIds[index]) {
                    state = fromStates[savedIndex];
                }
            }

            if (state == fromStatus) {
                return index;
            }
        }

        return -1;
    }

private:
    /** 独立したメモDB。 */
    ZigZagElliotAlertReviewStore store;

    /** 読取時のRun UID。 */
    string runUid;

    /** 読取時のAlert ID。 */
    long alertId;

    /** 競合確認用の読取世代。 */
    long revision;

    /** 最後に保存された状態。 */
    int savedStatus;

    /** 最後に保存されたメモ。 */
    string savedNote;
};

#endif
