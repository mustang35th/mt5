//+------------------------------------------------------------------+
//|                                     DrawObjectDeletionNotice.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
#define MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH

#include <Mstng\Common\DrawWorkload.mqh>

/**
 * 波動とZigZag線の削除通知を各8件まで保持する。上限超過時だけ対象の種類を一巡する。
 */
class DrawObjectDeletionNotice {
public:
    /**
     * 同名の通知はまとめ、満杯の場合は同じ種類の通知を一巡照合へ集約する。
     */
    void remember(const string fromName, const bool fromWave) {
        // 一巡開始前の削除はすべて次の照合に含まれる。開始後の新しい削除は個別に受け付ける。
        if (fromName == "" || (fromWave && this.waveRemaining < 0) || (!fromWave && this.lineRemaining < 0)) {
            return;
        }

        int start = this.first(fromWave);
        int end = start + ArraySize(this.names) / 2;
        for (int i = start; i < end; i++) {
            if (this.names[i] == fromName) {
                return;
            }

            if (this.names[i] == "") {
                this.names[i] = fromName;
                return;
            }
        }

        this.requestScan(fromWave);
        DrawWorkload::recordCheck(waveEventOverflow);
    }

    /**
     * 指定した種類の未確認通知が残っているかを返す。
     */
    bool pending(const bool fromWave) {
        return this.names[this.first(fromWave)] != "";
    }

    /**
     * 最も古い通知を取り出し、残りを次の確認に引き継ぐ。
     */
    string take(const bool fromWave) {
        int start = this.first(fromWave);
        int end = start + ArraySize(this.names) / 2;
        string name = this.names[start];
        for (int i = start; i < end - 1; i++) {
            this.names[i] = this.names[i + 1];
        }

        this.names[end - 1] = "";

        return name;
    }

    /**
     * 通知漏れの可能性がある種類だけ、次回から残り件数を管理する。
     */
    void requestScan(const bool fromWave) {
        // 通知を先に個別検索すると、後続の全件照合と同じ名前を二度検索してしまう。
        int start = this.first(fromWave);
        int end = start + ArraySize(this.names) / 2;
        for (int i = start; i < end; i++) {
            this.names[i] = "";
        }

        if (fromWave) {
            this.waveRemaining = -1;
        } else {
            this.lineRemaining = -1;
        }
    }

    /**
     * 通知上限超過時の補完照合が残っているかを返す。
     */
    bool scanning(const bool fromWave) {
        if (fromWave) {
            return this.waveRemaining != 0;
        }

        return this.lineRemaining != 0;
    }

    /**
     * 照合予算を確保した後に末尾から1件ずつ取り出す。配列縮小時は範囲を制限する。
     */
    int nextScan(const bool fromWave, const int fromCount) {
        int remaining = this.lineRemaining;
        if (fromWave) {
            remaining = this.waveRemaining;
        }

        if (remaining < 0 || remaining > fromCount) {
            remaining = fromCount;
        }

        if (remaining > 0) {
            remaining--;
        }

        if (fromWave) {
            this.waveRemaining = remaining;
        } else {
            this.lineRemaining = remaining;
        }

        if (fromCount <= 0) {
            return -1;
        }

        return remaining;
    }

private:
    /** 補完する波動要素数。-1は未開始。 */
    int waveRemaining;

    /** 補完するZigZag線数。-1は未開始。 */
    int lineRemaining;

    /** 前半はZigZag線、後半は波動の通知。 */
    string names[16];

    /**
     * 種類別の開始位置を返す。
     */
    int first(const bool fromWave) {
        if (fromWave) {
            return ArraySize(this.names) / 2;
        }

        return 0;
    }
};

#endif // MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
