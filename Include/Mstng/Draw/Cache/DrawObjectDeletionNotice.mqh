//+------------------------------------------------------------------+
//|                                     DrawObjectDeletionNotice.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
#define MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH

#include <Mstng\Common\DrawWorkload.mqh>

/**
 * 同じ種類の削除通知と補完照合の進捗をまとめて保持する。
 */
struct DrawDeletionGroup {
    /** 個別に確認する名前。空文字以降は未使用。 */
    string names[8];

    /** 補完照合の残り件数。-1は開始前、0は照合不要。 */
    int remaining;
};

/**
 * 波動とZigZag線の削除通知を各8件まで保持する。上限超過時だけ対象の種類を一巡する。
 */
class DrawObjectDeletionNotice {
public:
    /**
     * 同名の通知はまとめ、満杯の場合は同じ種類の通知を一巡照合へ集約する。
     */
    void remember(const string fromName, const bool fromWave) {
        int group = this.groupIndex(fromWave);
        // 一巡開始前の削除はすべて次の照合に含まれる。開始後の新しい削除は個別に受け付ける。
        if (fromName == "" || this.groups[group].remaining < 0) {
            return;
        }

        int capacity = ArraySize(this.groups[group].names);
        for (int i = 0; i < capacity; i++) {
            if (this.groups[group].names[i] == fromName) {
                return;
            }

            if (this.groups[group].names[i] == "") {
                this.groups[group].names[i] = fromName;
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
        return this.groups[this.groupIndex(fromWave)].names[0] != "";
    }

    /**
     * 最も古い通知を取り出し、残りを次の確認に引き継ぐ。
     */
    string take(const bool fromWave) {
        int group = this.groupIndex(fromWave);
        int capacity = ArraySize(this.groups[group].names);
        string name = this.groups[group].names[0];
        for (int i = 0; i < capacity - 1; i++) {
            this.groups[group].names[i] = this.groups[group].names[i + 1];
        }

        this.groups[group].names[capacity - 1] = "";

        return name;
    }

    /**
     * 通知漏れの可能性がある種類だけ、次回から残り件数を管理する。
     */
    void requestScan(const bool fromWave) {
        // 通知を先に個別検索すると、後続の全件照合と同じ名前を二度検索してしまう。
        int group = this.groupIndex(fromWave);
        int capacity = ArraySize(this.groups[group].names);
        for (int i = 0; i < capacity; i++) {
            this.groups[group].names[i] = "";
        }

        this.groups[group].remaining = -1;
    }

    /**
     * 通知上限超過時の補完照合が残っているかを返す。
     */
    bool scanning(const bool fromWave) {
        return this.groups[this.groupIndex(fromWave)].remaining != 0;
    }

    /**
     * 照合予算を確保した後に末尾から1件ずつ取り出す。配列縮小時は範囲を制限する。
     */
    int nextScan(const bool fromWave, const int fromCount) {
        int group = this.groupIndex(fromWave);
        int remaining = this.groups[group].remaining;

        if (remaining < 0 || remaining > fromCount) {
            remaining = fromCount;
        }

        if (remaining > 0) {
            remaining--;
        }

        this.groups[group].remaining = remaining;

        if (fromCount <= 0) {
            return -1;
        }

        return remaining;
    }

private:
    /** ZigZag線と波動の通知を独立に管理する。 */
    DrawDeletionGroup groups[2];

    /**
     * ZigZag線は0、波動は1を返す。
     */
    int groupIndex(const bool fromWave) {
        if (fromWave) {
            return 1;
        }

        return 0;
    }
};

#endif // MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
