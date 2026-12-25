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
#include <Mstng\Draw\Cache\DrawObjectDeletionNotice.mqh>

/**
 * 波動オブジェクトとZigZag線の消失確認を描画順の添字で分散する。
 * 対象数に応じた間隔で確認対象を追加し、時間切れの場合は各組の未確認位置を次の描画へ引き継ぐ。
 */
class DrawObjectCheckSchedule {
public:
    /**
     * 通常版で削除通知を購読できた場合だけ、過去Waveの定期確認を減らす。
     */
    static void setDeleteEvents(const bool fromEnabled) {
        deleteEvents = fromEnabled;
    }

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
        ArrayInitialize(this.historyPhase, 0);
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

        int retained = this.auditDeletions(fromApplied, fromCount);
        if (retained < 0) {
            retained = this.auditScheduled(fromApplied, fromCount);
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

        // 初回、件数の変化、時計の巻戻り、一巡以上の中断後は過去も先に確認する。
        bool alternate = deleteEvents && DrawObjectCheckBudget::isPaired();
        if (this.dueGroups == this.groupCount || fromCount != this.count || !alternate) {
            ArrayInitialize(this.historyPhase, 0);
        }

        this.lastTick = now;
        this.budget.reset();
        this.trim(fromCount);
        for (int i = 0; i < this.groupCount && i < this.count; i++) {
            if (this.positions[i] < 0 && this.isDue(i)) {
                this.positions[i] = i;
                if (alternate) {
                    if (this.historyPhase[i] == 1) {
                        this.historyPhase[i] = 2;
                    } else {
                        this.historyPhase[i] = 1;
                    }
                }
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

    /** 通常版のチャートで削除通知を購読できた場合true。 */
    static bool deleteEvents;

    /** 未照合の削除通知。 */
    static DrawObjectDeletionNotice deletions;

    /** この巡回に割り当てた確認時間。 */
    DrawObjectCheckBudget budget;

    /** 組ごとの次の確認位置。確認待ちがなければ-1。 */
    int positions[12];

    /** 0は初回・通常確認、1は過去も確認、2は過去だけ省略。保留中の組は切り替えない。 */
    int historyPhase[12];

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

    /**
     * 削除通知を先に照合する。すべて確認できた場合は-1、欠落または時間切れなら保持件数を返す。
     */
    template<typename DrawValue>
    int auditDeletions(DrawValue &fromApplied[], const int fromCount) {
        while (deletions.pending(checkingWaves)) {
            if (!this.budget.canCheck()) {
                return fromCount;
            }

            string deleted = deletions.take(checkingWaves);
            for (int i = 0; i < fromCount; i++) {
                if (fromApplied[i].name != deleted) {
                    continue;
                }

                if (!this.checkApplied(fromApplied, i, workloadRepairFind)) {
                    return i;
                }

                break;
            }
        }

        return -1;
    }

    /**
     * 巡回期限が来た要素を調べ、欠落した要素の直前までを保持する。
     */
    template<typename DrawValue>
    int auditScheduled(DrawValue &fromApplied[], const int fromCount) {
        // nextIndexで件数・時間の予算を消費する前に、省略対象だけを読み飛ばす。
        bool alternate = deleteEvents && DrawObjectCheckBudget::isPaired();
        if (alternate) {
            for (int i = 0; i < this.groupCount; i++) {
                this.skipHistory(fromApplied, i);
            }
        }

        for (int index = this.nextIndex(); index >= 0; index = this.nextIndex()) {
            if (!this.checkApplied(fromApplied, index, workloadAuditFind)) {
                return index;
            }

            if (alternate) {
                this.skipHistory(fromApplied, index % this.groupCount);
            }
        }

        return fromCount;
    }

    /**
     * 2周目の組では過去の波動ラベルとZigZag線だけを省く。削除通知の確認には使用しない。
     */
    template<typename DrawValue>
    void skipHistory(DrawValue &fromApplied[], const int fromGroup) {
        int index = this.positions[fromGroup];
        if (index < 0 || this.historyPhase[fromGroup] != 2) {
            return;
        }

        while (index < this.count && fromApplied[index].history) {
            index += this.groupCount;
        }

        if (index >= this.count) {
            index = -1;
        }

        this.positions[fromGroup] = index;
    }

    /**
     * 欠落した描画要素を無効化し、次回の巡回位置を調整する。
     */
    template<typename DrawValue>
    bool checkApplied(DrawValue &fromApplied[], const int fromIndex, const ENUM_DRAW_WORKLOAD_GROUP fromPurpose) {
        if (DrawSyncTiming::findObject(0, fromApplied[fromIndex].name, fromPurpose) >= 0) {
            return true;
        }

        fromApplied[fromIndex].valid = false;
        this.trim(fromIndex);

        return false;
    }
};

bool DrawObjectCheckSchedule::checkingWaves = false;
bool DrawObjectCheckSchedule::deleteEvents = false;
DrawObjectDeletionNotice DrawObjectCheckSchedule::deletions;

#endif // MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
