//+------------------------------------------------------------------+
//|                                      DrawObjectCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckBudget.mqh>
#include <Mstng\Draw\Cache\DrawObjectDeletionNotice.mqh>
#include <Mstng\Draw\Cache\DrawObjectSubscription.mqh>

/** 過去の波動ラベルとZigZag線を確認する巡回段階。 */
enum DrawObjectHistoryPhase {
    waveAuditInitial,
    waveAuditAll,
    waveAuditLatest
};

/**
 * 同じ期限で巡回する組の確認位置と過去分の確認段階。
 */
struct DrawObjectCheckGroup {
    /** 次の確認位置。確認待ちがなければ-1。 */
    int position;

    /** 予約時にのみ進める過去分の確認段階。 */
    DrawObjectHistoryPhase phase;
};

/**
 * 波動オブジェクトとZigZag線の消失確認を描画順の添字で分散する。
 * 対象数に応じた間隔で確認対象を追加し、時間切れの場合は各組の未確認位置を次の描画へ引き継ぐ。
 */
class DrawObjectCheckSchedule {
public:
    /**
     * 購読開始時に実際のチャート設定を再確認する。
     */
    static void setDeleteEvents(const bool fromEnabled) {
        subscription.setEnabled(fromEnabled);
    }

    /**
     * 削除通知を受信でき、線・波動とも未処理の通知がない場合だけ定期照合を省略できる。
     */
    static bool canSkipBackgroundAudit() {
        return subscription.canSkipAudit() && !hasPendingDeletion();
    }

    /**
     * 待機中にも削除通知と上限超過分の照合を進める。
     */
    static bool hasPendingDeletion() {
        return deletions.pending(false) || deletions.pending(true) || deletions.scanning(false) || deletions.scanning(true);
    }

    /**
     * 同じ描画のZigZag線と波動に合計5msを割り当てる。
     * 前回の線確認で使い切った場合は、今回だけ波動を優先する。
     * @param fromIdle 分析結果と表示条件の一致を確認済みの場合true
     */
    static void beginPair(const bool fromIdle = false) {
        if (subscription.refresh()) {
            deletions.requestScan(false);
            deletions.requestScan(true);
        }

        idlePair = fromIdle;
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
        idlePair = false;
        DrawObjectCheckBudget::endPair();
    }

    /**
     * 削除通知は種類別にまとめ、次の照合で再作成済みかを確認する。
     * 自身が削除・再生成した同名オブジェクトを再度破棄しない。
     */
    static void noticeDeletion(const string fromName, const bool fromWave) {
        DrawWorkload::recordCheck(waveEventNotice);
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
        this.groupCount = ArraySize(this.groups);
        this.firstGroup = 0;
        this.dueGroups = 0;
        this.lastTick = 0;
        this.slotTick = 0;
        this.backgroundSlot = false;
        this.invalidateQuiet();
        this.nextGroup = 0;
        this.count = 0;
        this.budget.reset();
        this.alternateHistory = false;
        for (int i = 0; i < this.groupCount; i++) {
            this.groups[i].position = -1;
            this.groups[i].phase = waveAuditInitial;
        }
    }

    /**
     * 描画・確認失敗時は未確認位置を保ち、次の正常巡回まで通常間隔に戻す。
     */
    void invalidateQuiet() {
        this.viewRevision = -1;
        this.quietReady = false;
        this.quietEligible = false;
    }

    /**
     * 波動要素・ZigZag線のうち、期限が来た要素だけを照合する。
     * 欠落位置を無効にし、描画順を維持して再利用できる先頭の件数を返す。
     */
    template<typename DrawValue>
    int audit(DrawValue &fromApplied[], const int fromCount) {
        this.repairRequested = false;
        if (DrawObjectCheckBudget::isPaired() && (subscription.isVerified() || deletions.scanning(checkingWaves))) {
            this.auditNotifications(fromApplied, fromCount);

            return fromCount;
        }

        return this.auditPeriodic(fromApplied, fromCount);
    }

    /**
     * 欠落していた1要素の再作成結果を記録し、反映の成否を返す。
     */
    bool recordRestore(const bool fromSucceeded) {
        if (fromSucceeded) {
            DrawWorkload::recordCheck(waveEventRestored);
        } else {
            DrawWorkload::recordCheck(waveEventRestoreFailed);
        }

        return fromSucceeded;
    }

    /**
     * 保留中の消失確認で再描画が必要か判定する。
     */
    template<typename DrawValue>
    bool needsRepair(DrawValue &fromApplied[]) {
        int appliedCount = ArraySize(fromApplied);

        return this.audit(fromApplied, appliedCount) < appliedCount || this.repairRequested;
    }

    /**
     * 描画順と名前が一致する範囲だけを確認する。時計の巻戻りと一巡以上の経過時は全組を対象にする。
     * 前回途中で止まった組には、新しい期限が来ても未確認の位置を優先する。
     */
    void begin(const int fromCount) {
        ulong now = GetTickCount64();
        ulong interval = this.resolveSlotInterval(fromCount, now);
        this.advanceSlots(now, interval);
        this.backgroundSlot = interval >= drawAuditBackgroundWaveSlotMs;
        bool restartHistory = this.dueGroups == this.groupCount || fromCount != this.count || !this.alternateHistory;
        this.lastTick = now;
        this.budget.reset();
        this.trim(fromCount);
        this.reserveDueGroups(restartHistory);
    }

    /**
     * 今回の描画で新たに確認期限を迎えた添字ならtrue。
     */
    bool isDue(const int fromIndex) {
        return this.dueGroups > 0
            && (fromIndex + this.groupCount - this.firstGroup) % this.groupCount < this.dueGroups;
    }

    /**
     * 組別またはタイマー共有の上限に達したら、未確認の位置を残して止める。
     * @return 今回確認する添字。確認完了または時間切れの場合は-1。
     */
    int nextIndex() {
        for (int i = 0; i < this.groupCount; i++) {
            int group = (this.nextGroup + i) % this.groupCount;
            int index = this.groups[group].position;
            if (index < 0) {
                continue;
            }

            if (!this.budget.canCheck() || !this.auditBudget.allow(this.lastTick, auditOtherDeferred)) {
                return -1;
            }

            this.nextGroup = (group + 1) % this.groupCount;
            this.advancePosition(index);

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
            if (this.groups[i].position >= this.count) {
                this.groups[i].position = -1;
            } else if (this.groups[i].position >= 0) {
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

    /** 前回と同じ分析結果・表示条件を確認済みの場合true。 */
    static bool idlePair;

    /** 線と波動で共有する削除通知の購読状態。 */
    static DrawObjectSubscription subscription;

    /** 削除が確認された要素の部分復元が必要な場合true。 */
    bool repairRequested;

    /** 未照合の削除通知。 */
    static DrawObjectDeletionNotice deletions;

    /** この巡回に割り当てた確認時間。 */
    DrawObjectCheckBudget budget;

    /** タイマー共有の上限で保留した定期確認の再開を、線と波動で個別に管理する。 */
    DrawAuditBudget auditBudget;

    /** 同じ期限の要素をまとめて巡回する組。 */
    DrawObjectCheckGroup groups[12];

    /** 削除通知を購読した組み合わせ描画で、過去分を交互に確認する場合true。 */
    bool alternateHistory;

    /** 前回の描画時刻。ミリ秒。 */
    ulong lastTick;

    /** 確認期限を迎えた最後の組の基準時刻（ミリ秒）。 */
    ulong slotTick;

    /** 前回は背面の長い確認間隔を使ったか。 */
    bool backgroundSlot;

    /** 前回確認時の画面変更・上下FITの通し番号。 */
    long viewRevision;

    /** 表示条件が変わらず、削除通知の照合待ちもない場合true。 */
    bool quietEligible;

    /** 静止した状態で1組の確認を終え、次の組から巡回間隔を延長できる場合true。 */
    bool quietReady;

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
     * 削除通知を購読した組み合わせ描画で、静止中の確認を1組終えた場合だけ間隔を延ばす。
     * 状態が変わった回は通常間隔に戻し、未確認位置は維持する。
     */
    ulong resolveSlotInterval(const int fromCount, const ulong fromNow) {
        long revision = DrawChartViewCache::getViewRevision();
        this.alternateHistory = subscription.isRequested() && DrawObjectCheckBudget::isPaired();
        // 背面の表示範囲変更だけではオブジェクトは消えない。削除通知・確認失敗は従来どおり優先する。
        bool background = DrawChartActivity::isBackground();
        bool keepAudit = this.viewRevision == revision || (background && this.viewRevision >= 0 && this.quietReady);
        this.quietEligible = this.alternateHistory && keepAudit && this.count == fromCount
            && fromNow >= this.lastTick && !deletions.pending(checkingWaves);
        this.viewRevision = revision;
        if (!this.quietEligible) {
            this.quietReady = false;
        }

        if (!this.quietReady) {
            return DrawObjectCheckBudget::slotMillis(fromCount);
        }

        // 背面では分析に伴う確認も静止時と同じ周期にする。削除通知と件数変更は上で除外済み。
        if (background && !checkingWaves) {
            return drawAuditBackgroundLineSlotMs;
        }

        if (background) {
            return drawAuditBackgroundWaveSlotMs;
        }

        if (idlePair) {
            return drawAuditIdleWaveSlotMs;
        }

        return drawAuditQuietWaveSlotMs;
    }

    /**
     * 同じ組の次の確認対象へ進める。
     */
    void advancePosition(const int fromIndex) {
        int group = fromIndex % this.groupCount;
        int next = fromIndex + this.groupCount;
        if (next >= this.count) {
            next = -1;
        }

        this.groups[group].position = next;
    }

    /**
     * 前回の予約直後の組から順に進める。間隔が切り替わっても時刻から組番号を引き直さない。
     */
    void advanceSlots(const ulong fromNow, const ulong fromInterval) {
        // 検査グループの周期だけをずらし、削除通知と経過時間は実時刻で扱う。
        ulong shift = DrawSyncPolicy::getDisplayShift();
        ulong shifted = fromNow + shift;
        if (shift > 0) {
            // 上下FITの基準秒より1秒先に波動の確認枠を進める。
            shifted += 1000;
        }

        if (fromNow < this.lastTick || shifted < this.slotTick) {
            this.slotTick = shifted - shifted % fromInterval;
            this.firstGroup = (int)((shifted / fromInterval) % (ulong)this.groupCount);
            this.dueGroups = this.groupCount;

            return;
        }

        this.firstGroup = (this.firstGroup + this.dueGroups) % this.groupCount;
        ulong slots = (shifted - this.slotTick) / fromInterval;
        this.slotTick += slots * fromInterval;
        // 背面の長い間隔から通常周期へ戻る時、静止中に省いた確認は遡らない。
        // 未完了の確認位置・削除通知は維持し、前面復帰時は従来どおり追いつく。
        if (this.backgroundSlot && this.alternateHistory && fromInterval < drawAuditBackgroundWaveSlotMs
                && slots > 1 && DrawChartActivity::isBackground()) {
            slots = 1;
        }

        if (slots >= (ulong)this.groupCount) {
            this.dueGroups = this.groupCount;
            this.firstGroup = (this.firstGroup + (int)(slots % (ulong)this.groupCount)) % this.groupCount;
        } else {
            this.dueGroups = (int)slots;
        }
    }

    /**
     * 期限を迎えた組を予約する。件数変更・時計の巻戻り・長時間中断後は過去分も確認する。
     * 途中で保留した組は未確認位置を引き継ぎ、確認段階を進めない。
     */
    void reserveDueGroups(const bool fromRestartHistory) {
        for (int i = 0; i < this.groupCount; i++) {
            if (fromRestartHistory) {
                this.groups[i].phase = waveAuditInitial;
            }

            if (i >= this.count || this.groups[i].position >= 0 || !this.isDue(i)) {
                continue;
            }

            this.groups[i].position = i;
            if (this.alternateHistory) {
                this.advanceHistoryPhase(i);
            }
        }
    }

    /**
     * 最初の予約では過去分も確認し、その後は組ごとに一巡おきに省略する。
     */
    void advanceHistoryPhase(const int fromGroup) {
        if (this.groups[fromGroup].phase == waveAuditAll) {
            this.groups[fromGroup].phase = waveAuditLatest;
        } else {
            this.groups[fromGroup].phase = waveAuditAll;
        }
    }

    /**
     * 通知とあふれた分の再確認だけを行い、後続要素の描画順を維持する。
     */
    template<typename DrawValue>
    void auditNotifications(DrawValue &fromApplied[], const int fromCount) {
        if (subscription.isVerified()) {
            DrawWorkload::recordCheck(waveEventOnlyPass);
        }

        if (!deletions.pending(checkingWaves) && !deletions.scanning(checkingWaves)) {
            return;
        }

        this.budget.reset();
        if (!this.budget.isBlocked()) {
            this.auditNotices(fromApplied, fromCount);
            this.budget.finish();
        }
    }

    /**
     * 通知が使えない場合は、受信済みの削除を先に処理して定期巡回を続ける。
     */
    template<typename DrawValue>
    int auditPeriodic(DrawValue &fromApplied[], const int fromCount) {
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
     * 通知を1件取り出し、現在も管理中の名前だけを照合対象にする。
     */
    template<typename DrawValue>
    int takeDeletedIndex(DrawValue &fromApplied[], const int fromCount) {
        string deleted = deletions.take(checkingWaves);
        for (int i = 0; i < fromCount; i++) {
            if (fromApplied[i].name == deleted) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 通知された名前を照合する。同名で再作成した要素はそのまま使い、消失した要素だけ再作成する。
     * 通知があふれた場合は既存の時間・件数上限で一巡する。
     */
    template<typename DrawValue>
    void auditNotices(DrawValue &fromApplied[], const int fromCount) {
        while (deletions.pending(checkingWaves) || deletions.scanning(checkingWaves)) {
            if (!this.budget.canCheck()) {
                return;
            }

            int index = -1;
            if (deletions.pending(checkingWaves)) {
                index = this.takeDeletedIndex(fromApplied, fromCount);
            } else {
                index = deletions.nextScan(checkingWaves, fromCount);
            }

            if (index < 0 || !fromApplied[index].valid || fromApplied[index].missing) {
                continue;
            }

            if (!this.existsApplied(fromApplied, index, workloadRepairFind)) {
                fromApplied[index].missing = true;
                this.repairRequested = true;
                DrawWorkload::recordCheck(waveEventMissing);
            }
        }
    }

    /**
     * 削除通知を先に照合する。すべて確認できた場合は-1、欠落または時間切れなら保持件数を返す。
     */
    template<typename DrawValue>
    int auditDeletions(DrawValue &fromApplied[], const int fromCount) {
        while (deletions.pending(checkingWaves)) {
            if (!this.budget.canCheck()) {
                return fromCount;
            }

            int index = this.takeDeletedIndex(fromApplied, fromCount);
            if (index < 0) {
                continue;
            }

            if (!this.checkApplied(fromApplied, index, workloadRepairFind)) {
                return index;
            }

            // 再作成済みの同一要素を、直後の定期確認でも検索しない。
            if (this.groups[index % this.groupCount].position == index) {
                this.advancePosition(index);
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
        if (this.alternateHistory) {
            for (int i = 0; i < this.groupCount; i++) {
                this.skipHistory(fromApplied, i);
            }
        }

        this.budget.beginScheduled(this.quietReady, this.alternateHistory && !checkingWaves);
        for (int index = this.nextIndex(); index >= 0; index = this.nextIndex()) {
            if (!this.checkApplied(fromApplied, index, workloadAuditFind)) {
                return index;
            }

            if (this.alternateHistory) {
                int group = index % this.groupCount;
                this.skipHistory(fromApplied, group);
                if (this.quietEligible && this.groups[group].position < 0) {
                    this.quietReady = true;
                }
            }

            // 次の位置を取り出す前に中断し、残りは次回の巡回へ引き継ぐ。
            if (this.budget.reachedScheduledLimit()) {
                break;
            }
        }

        return fromCount;
    }

    /**
     * 2周目の組では過去の波動ラベルとZigZag線だけを省く。削除通知の確認には使用しない。
     */
    template<typename DrawValue>
    void skipHistory(DrawValue &fromApplied[], const int fromGroup) {
        int index = this.groups[fromGroup].position;
        if (index < 0 || this.groups[fromGroup].phase != waveAuditLatest) {
            return;
        }

        while (index < this.count && fromApplied[index].history) {
            index += this.groupCount;
        }

        if (index >= this.count) {
            index = -1;
        }

        this.groups[fromGroup].position = index;
    }

    /**
     * 欠落した描画要素を無効化し、次回の巡回位置を調整する。
     */
    template<typename DrawValue>
    bool checkApplied(DrawValue &fromApplied[], const int fromIndex, const ENUM_DRAW_WORKLOAD_GROUP fromPurpose) {
        if (this.existsApplied(fromApplied, fromIndex, fromPurpose)) {
            return true;
        }

        fromApplied[fromIndex].valid = false;
        this.invalidateQuiet();
        this.trim(fromIndex);

        return false;
    }

    /**
     * 線と波動で存在判定を共有し、削除通知は定期確認の共有上限に含めない。
     */
    template<typename DrawValue>
    bool existsApplied(DrawValue &fromApplied[], const int fromIndex, const ENUM_DRAW_WORKLOAD_GROUP fromPurpose) {
        if (!checkingWaves && DrawObjectCheckBudget::isPaired()) {
            if (fromPurpose == workloadRepairFind) {
                DrawWorkload::recordCheck(waveLineDeletionCheck);
            } else if (fromApplied[fromIndex].history) {
                DrawWorkload::recordCheck(waveLineHistoryCheck);
            } else {
                DrawWorkload::recordCheck(waveLineCurrentCheck);
            }
        }

        if (fromPurpose == workloadAuditFind) {
            return DrawAuditBudget::find(0, fromApplied[fromIndex].name, true) >= 0;
        }

        return DrawSyncTiming::findObject(0, fromApplied[fromIndex].name, fromPurpose) >= 0;
    }
};

bool DrawObjectCheckSchedule::checkingWaves = false;
bool DrawObjectCheckSchedule::idlePair = false;
DrawObjectSubscription DrawObjectCheckSchedule::subscription;
DrawObjectDeletionNotice DrawObjectCheckSchedule::deletions;

#endif // MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
