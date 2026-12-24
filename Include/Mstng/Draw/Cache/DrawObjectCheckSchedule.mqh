//+------------------------------------------------------------------+
//|                                      DrawObjectCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckBudget.mqh>

/**
 * 波動とZigZag線ごとに直近の削除通知を保持し、次の照合で一度だけ渡す。
 */
class DrawObjectDeletionNotice {
public:
    /**
     * 同じ種類の通知は最新の名前に更新する。
     */
    void remember(const string fromName, const bool fromWave) {
        if (fromWave) {
            this.wave = fromName;
        } else {
            this.line = fromName;
        }
    }

    /**
     * 対象の通知だけを取り出し、確認対象から外す。
     */
    string take(const bool fromWave) {
        string name = this.line;
        if (fromWave) {
            name = this.wave;
        }

        this.remember("", fromWave);

        return name;
    }

private:
    /** 波動の削除通知。 */
    string wave;

    /** ZigZag線の削除通知。 */
    string line;
};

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
        checkingWaves = false;
        DrawObjectCheckBudget::beginPair();
    }

    /**
     * 線の照合だけを差し引き、途中の描画やラベル計算は予算に含めない。
     */
    static void beginWaves() {
        checkingWaves = true;
        DrawObjectCheckBudget::beginWaves();
    }

    /**
     * 単独の描画では従来の5msを適用する。
     */
    static void endPair() {
        DrawObjectCheckBudget::endPair();
    }

    /**
     * 削除通知は種類別にまとめ、次の照合で再作成済みかを確認する。
     * 自身が削除・再生成した同名オブジェクトを再度破棄しない。
     */
    static void noticeDeletion(const string fromName, const bool fromWave) {
        deletions.remember(fromName, fromWave);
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
        this.budget.reset();
        ArrayInitialize(this.positions, -1);
    }

    /**
     * 波動要素・ZigZag線のうち、期限が来た要素だけを照合する。
     * 欠落位置を無効にし、描画順を維持して再利用できる先頭の件数を返す。
     */
    template<typename DrawValue>
    int audit(DrawValue &fromApplied[], const int fromCount) {
        this.begin(fromCount);
        if (this.budget.isBlocked()) {
            return fromCount;
        }

        string deleted = deletions.take(checkingWaves);
        if (deleted != "") {
            for (int i = 0; i < fromCount; i++) {
                if (fromApplied[i].name == deleted) {
                    if (this.budget.canCheck() && DrawSyncTiming::findObject(0, deleted) < 0) {
                        fromApplied[i].valid = false;
                        this.trim(i);
                        this.budget.finish();

                        return i;
                    }

                    break;
                }
            }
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

        this.budget.finish();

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
        ulong slotMillis = DrawObjectCheckBudget::slotMillis(fromCount);
        ulong now = GetTickCount64();
        ulong previousSlot = this.lastTick / slotMillis;
        ulong currentSlot = now / slotMillis;
        this.firstGroup = (int)(previousSlot % (ulong)this.groupCount);
        this.dueGroups = this.groupCount;
        if (now >= this.lastTick && currentSlot - previousSlot < (ulong)this.groupCount) {
            this.dueGroups = (int)(currentSlot - previousSlot);
        }

        this.lastTick = now;
        this.budget.reset();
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

            if (!this.budget.canCheck()) {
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
    /** 今回の確認対象が波動要素の場合true。 */
    static bool checkingWaves;

    /** 未照合の削除通知。 */
    static DrawObjectDeletionNotice deletions;

    /** この巡回に割り当てた確認時間。 */
    DrawObjectCheckBudget budget;

    /** 組ごとの次の確認位置。確認待ちがなければ-1。 */
    int positions[12];

    /** 前回の描画時刻。ミリ秒。 */
    ulong lastTick;

    /** 次に確認する組の探索開始位置。 */
    int nextGroup;

    /** 前回と同じ構成で残す要素数。 */
    int count;

    /** 1周期の組数。 */
    int groupCount;

    /** 今回の確認を始める組。 */
    int firstGroup;

    /** 今回確認する組数。 */
    int dueGroups;
};

bool DrawObjectCheckSchedule::checkingWaves = false;
DrawObjectDeletionNotice DrawObjectCheckSchedule::deletions;

#endif // MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
