//+------------------------------------------------------------------+
//|                                      DrawObjectCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 波動オブジェクトとZigZag線の消失確認を描画順の添字で分散する。
 * 5秒ごとに確認対象を追加し、時間切れの場合は各組の未確認位置を次の描画へ引き継ぐ。
 */
class DrawObjectCheckSchedule {
public:
    /**
     * 同じ描画のZigZag線と波動に合計5msを割り当てる。
     * 前回の線確認で使い切った場合は、今回だけ波動を優先する。
     */
    static void beginPair() {
        paired = true;
        remainingUs = 5000;
        limitUs = 2500;
        if (wavesFirst) {
            limitUs = 0;
        }
    }

    /**
     * 線の照合だけを差し引き、途中の描画やラベル計算は予算に含めない。
     */
    static void beginWaves() {
        wavesFirst = remainingUs == 0;
        limitUs = remainingUs;
    }

    /**
     * 単独の描画では従来の5msを適用する。
     */
    static void endPair() {
        paired = false;
    }

    /**
     * 未描画の状態で初期化する。
     */
    DrawObjectCheckSchedule() {
        this.reset();
    }

    /**
     * 描画対象の解放時に、確認待ちと直前の時刻を破棄する。
     */
    void reset() {
        this.groupCount = ArraySize(this.positions);
        this.firstGroup = 0;
        this.dueGroups = 0;
        this.lastTick = 0;
        this.nextGroup = 0;
        this.count = 0;
        this.started = false;
        ArrayInitialize(this.positions, -1);
    }

    /**
     * 波動要素・ZigZag線のうち、期限が来た要素だけを照合する。
     * 欠落位置を無効にし、描画順を維持して再利用できる先頭の件数を返す。
     */
    template<typename DrawValue>
    int audit(DrawValue &fromApplied[], const int fromCount) {
        this.begin(fromCount);
        if (paired && limitUs == 0) {
            return fromCount;
        }

        int retained = fromCount;
        for (int index = this.nextIndex(); index >= 0; index = this.nextIndex()) {
            if (DrawSyncTiming::findObject(0, fromApplied[index].name) < 0) {
                fromApplied[index].valid = false;
                this.trim(index);
                retained = index;
                break;
            }
        }

        if (paired && this.started) {
            ulong now = GetMicrosecondCount();
            if (now < this.startMicros || now - this.startMicros >= remainingUs) {
                remainingUs = 0;
            } else {
                remainingUs -= now - this.startMicros;
            }
        }

        return retained;
    }

    /**
     * 保留中の消失確認で再描画が必要か判定する。
     */
    template<typename DrawValue>
    bool needsRepair(DrawValue &fromApplied[]) {
        int appliedCount = ArraySize(fromApplied);

        return this.audit(fromApplied, appliedCount) < appliedCount;
    }

    /**
     * 描画順と名前が一致する範囲だけを確認する。時計の巻戻りと一巡以上の経過時は全組を対象にする。
     * 前回途中で止まった組には、新しい期限が来ても未確認の位置を優先する。
     */
    void begin(const int fromCount) {
        const ulong slotMillis = 5000;
        ulong now = GetTickCount64();
        ulong previousSlot = this.lastTick / slotMillis;
        ulong currentSlot = now / slotMillis;
        this.firstGroup = (int)(previousSlot % (ulong)this.groupCount);
        this.dueGroups = this.groupCount;
        if (now >= this.lastTick && currentSlot - previousSlot < (ulong)this.groupCount) {
            this.dueGroups = (int)(currentSlot - previousSlot);
        }

        this.lastTick = now;
        this.started = false;
        this.trim(fromCount);
        for (int i = 0; i < this.groupCount && i < this.count; i++) {
            if (this.positions[i] < 0 && this.isDue(i)) {
                this.positions[i] = i;
            }
        }
    }

    /**
     * 今回の描画で新たに確認期限を迎えた添字ならtrue。
     */
    bool isDue(const int fromIndex) {
        return this.dueGroups > 0
            && (fromIndex + this.groupCount - this.firstGroup) % this.groupCount < this.dueGroups;
    }

    /**
     * 確認待ちの組を順に巡回し、1件目から確認時間の上限に達したら未確認の位置を残して止める。
     * @return 今回確認する添字。確認完了または時間切れの場合は-1。
     */
    int nextIndex() {
        for (int i = 0; i < this.groupCount; i++) {
            int group = (this.nextGroup + i) % this.groupCount;
            int index = this.positions[group];
            if (index < 0) {
                continue;
            }

            ulong now = GetMicrosecondCount();
            if (!this.started) {
                this.started = true;
                this.startMicros = now;
            } else if (now < this.startMicros || now - this.startMicros >= 5000
                    || (paired && now - this.startMicros >= limitUs)) {
                return -1;
            }

            this.nextGroup = (group + 1) % this.groupCount;
            this.positions[group] = index + this.groupCount;
            if (this.positions[group] >= this.count) {
                this.positions[group] = -1;
            }

            return index;
        }

        this.nextGroup = 0;

        return -1;
    }

    /**
     * 削除・再作成する範囲の確認待ちを取り消す。
     */
    void trim(const int fromCount) {
        this.count = fromCount;
        bool pending = false;
        for (int i = 0; i < this.groupCount; i++) {
            if (this.positions[i] >= this.count) {
                this.positions[i] = -1;
            } else if (this.positions[i] >= 0) {
                pending = true;
            }
        }

        if (!pending) {
            this.nextGroup = 0;
        }
    }

private:
    /** 同じインジケーターの直列描画で時間を共有中の場合true。 */
    static bool paired;

    /** 線の照合で時間を使い切り、次回は波動から確認する場合true。 */
    static bool wavesFirst;

    /** 2種類の照合に残っている合計時間（マイクロ秒）。 */
    static ulong remainingUs;

    /** 現在の照合に使える時間（マイクロ秒）。 */
    static ulong limitUs;

    /** 組ごとの次の確認位置。確認待ちがなければ-1。 */
    int positions[12];

    /** 前回の描画時刻。ミリ秒。 */
    ulong lastTick;

    /** 次に確認する組の探索開始位置。 */
    int nextGroup;

    /** 前回と同じ構成で残す要素数。 */
    int count;

    /** 今回の描画で存在確認を開始した場合true。 */
    bool started;

    /** 今回の最初の存在確認の開始時刻。マイクロ秒。 */
    ulong startMicros;

    /** 1周期の組数。 */
    int groupCount;

    /** 今回の確認を始める組。 */
    int firstGroup;

    /** 今回確認する組数。 */
    int dueGroups;
};

bool DrawObjectCheckSchedule::paired = false;
bool DrawObjectCheckSchedule::wavesFirst = false;
ulong DrawObjectCheckSchedule::remainingUs = 0;
ulong DrawObjectCheckSchedule::limitUs = 0;

#endif // MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
