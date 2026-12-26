//+------------------------------------------------------------------+
//|                                      DrawObjectAuditSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 既存オブジェクトの通常巡回と保存観測の優先巡回を管理する。
 * 所有配列やチャートを操作せず、確認する位置と処理を止める時点を決める。
 */
class DrawObjectAuditSchedule {
public:
    /**
     * 通常版でチャートの削除通知を受け取れる場合だけ、保存マーカーの定期確認を減らす。
     */
    static void setDeleteEvents(const bool fromEnabled) {
        deleteEvents = fromEnabled;
    }

    /**
     * 通常版でチャートの削除通知を受け取れる場合true。
     */
    static bool hasDeleteEvents() { return deleteEvents; }

    /**
     * 初期化・チャート変更・全件解放時に再開位置を破棄する。
     */
    void reset() {
        this.invalidateDeadline();
        this.auditIndex = 0;
        this.priorityIndex = 0;
        this.historyFirst = false;
        this.auditTick = 0;
        this.slowTick = 0;
        this.overBudgetTick = 0;
    }

    /**
     * 配列を詰める前の通常巡回位置を返す。
     */
    int position() { return this.auditIndex; }

    /**
     * 新規作成・優先度変更・削除通知で前回の確認期限を破棄する。
     */
    void invalidateDeadline() {
        this.nextMarkerTick = 0;
    }

    /**
     * 共有上限で未確認の要素を次回の同じ巡回で再試行する。
     */
    void retryCurrent() {
        if (this.priority) {
            this.priorityIndex--;
        } else {
            this.auditIndex--;
        }

        if (this.prioritized) {
            this.historyFirst = !this.priority;
        }
    }

    /**
     * 削除件数を差し引いた位置に通常巡回を合わせる。
     */
    void resumeAt(const int fromIndex) {
        this.invalidateDeadline();
        this.auditIndex = fromIndex;
    }

    /**
     * 分散時は前回から1秒空け、保存観測では分析・時間軸の担当秒を避ける。
     * 遅延で同じ枠に戻った場合や時計の巻き戻りは巡回を妨げない。
     */
    bool begin(const int fromCount, const ulong fromNow, const bool fromDistributed,
            const bool fromPrioritized, const long fromChartId, const bool fromFullRange = true) {
        if (fromDistributed && fromPrioritized && deleteEvents && this.count == fromCount
                && fromNow >= this.auditTick && fromNow < this.nextMarkerTick) {
            return false;
        }

        this.nextMarkerTick = 0;
        this.earliestTick = 0;
        this.trackDeadline = fromDistributed && fromPrioritized && deleteEvents && fromFullRange;
        this.count = fromCount;
        this.distributed = fromDistributed;
        this.prioritized = fromPrioritized;
        this.secondPassDue = false;
        this.priority = fromPrioritized && !this.historyFirst;
        this.remaining = fromCount;
        this.checks = 0;
        if (!fromDistributed) {
            return true;
        }

        if (fromPrioritized && this.overBudgetTick > 0
                && (fromNow < this.overBudgetTick || fromNow - this.overBudgetTick >= drawAuditRecoveryMs)) {
            this.overBudgetTick = 0;
        }

        if (fromPrioritized && this.slowTick > 0) {
            if (fromNow < this.slowTick || fromNow - this.slowTick >= drawAuditSlowHistoryMs) {
                this.slowTick = 0;
            } else if (fromNow - this.slowTick < drawAuditSlowPauseMs) {
                return false;
            }
        }

        if (this.auditTick > 0 && fromNow >= this.auditTick) {
            ulong elapsed = fromNow - this.auditTick;
            if (elapsed < drawAuditMinimumMs || (fromPrioritized && elapsed < drawAuditResumeMs
                    && DrawSyncPolicy::skipMarkerSlot(fromNow, fromChartId))) {
                return false;
            }
        }

        if (fromPrioritized) {
            this.checkLimit = this.markerLimit(fromNow);
            this.auditTick = fromNow;
            this.remaining = fromCount * 2;
        } else if (fromCount > drawAuditNormalThreshold) {
            this.auditTick = fromNow;
            this.remaining = (fromCount + drawAuditNormalGroups - 1) / drawAuditNormalGroups;
        }

        this.started = GetMicrosecondCount();

        return true;
    }

    /**
     * 優先巡回は直近・過去を各一巡し、時間切れの次回はもう一方から再開する。
     */
    int nextIndex() {
        if (this.remaining <= 0 || (this.prioritized && this.remaining == this.count && !this.secondPassDue)) {
            if (this.prioritized) {
                this.historyFirst = false;
                // 全件が期限内の一巡だけを採用する。時間切れ・予算待ち・部分照合では保存しない。
                if (this.trackDeadline && this.checks == 0) {
                    this.nextMarkerTick = this.earliestTick;
                }
            }

            return -1;
        }

        if (this.prioritized && this.remaining == this.count) {
            this.priority = !this.priority;
        }

        this.remaining--;

        return this.nextAuditIndex(this.priority, this.count);
    }

    /**
     * 通常巡回と個別確保で同じ確認間隔を使用する。
     */
    bool isFresh(const int fromIndex, const ulong fromNow, const ulong fromLast, const int fromExtraMs = 0) {
        return fromNow >= fromLast && fromNow - fromLast
            < (ulong)(drawAuditNormalMs + fromExtraMs + fromIndex % drawAuditNormalSlots * drawAuditNormalStepMs);
    }

    /**
     * 削除通知を受け取れる静止中のパネルだけ、ボタン・見出し・文字の追加間隔を延ばす。
     */
    int panelDelayMs(const int fromExtraMs, const bool fromQuiet) {
        if (!deleteEvents || !fromQuiet) {
            return fromExtraMs;
        }

        if (fromExtraMs == drawAuditPanelButtonMs) {
            return drawAuditQuietPanelButtonMs;
        }

        if (fromExtraMs == drawAuditPanelHeaderMs) {
            return drawAuditQuietPanelHeaderMs;
        }

        if (fromExtraMs == drawAuditPanelLabelMs) {
            return drawAuditQuietPanelLabelMs;
        }

        return fromExtraMs;
    }

    /**
     * マーカーの定期確認に成功した場合だけ、最長の確認間隔に達するまで回数を進める。
     */
    int nextHistoryChecks(const int fromChecks) {
        if (!deleteEvents) {
            return 0;
        }

        if (fromChecks >= drawAuditMaxHistoryChecks) {
            return drawAuditMaxHistoryChecks;
        }

        return fromChecks + 1;
    }

    /**
     * 保存マーカーは削除通知を優先し、通知の取りこぼしに備えて定期確認も残す。
     * 未購読時は直近10秒、過去45〜60秒の確認を維持する。
     */
    bool isDue(const int fromIndex, const ulong fromNow, const ulong fromLast, const bool fromPriority,
            const int fromHistoryChecks = 0, const bool fromKeepInterval = false) {
        if (!this.prioritized) {
            return !this.isFresh(fromIndex, fromNow, fromLast);
        }

        ulong interval = drawAuditHistoryMs;
        if (deleteEvents) {
            interval = drawAuditNotifiedHistoryMs;
            if (fromPriority) {
                interval = drawAuditNotifiedRecentMs;
                if (fromHistoryChecks >= drawAuditLongHistoryChecks) {
                    interval = drawAuditStableRecentMs;
                    if (fromKeepInterval) {
                        interval = drawAuditSelectedMs;
                    }
                }
            } else if (fromHistoryChecks >= drawAuditMaxHistoryChecks) {
                interval = drawAuditMaxHistoryMs;
            } else if (fromHistoryChecks >= drawAuditLongHistoryChecks) {
                interval = drawAuditLongHistoryMs;
            } else if (fromHistoryChecks > 0) {
                interval = drawAuditStableHistoryMs;
                if (this.count > drawAuditHistoryThreshold) {
                    interval = drawAuditLargeStableHistoryMs;
                }
            }
        } else if (fromPriority) {
            interval = drawAuditRecentMs;
        } else if (this.slowTick > 0) {
            interval = drawAuditSlowHistoryMs;
        } else if (this.count > drawAuditHistoryThreshold) {
            interval = drawAuditLargeHistoryMs;
        }

        bool due = fromNow < fromLast || fromNow - fromLast >= interval;
        if (this.trackDeadline && !due) {
            ulong deadline = fromLast + interval;
            if (this.earliestTick == 0 || deadline < this.earliestTick) {
                this.earliestTick = deadline;
            }
        }

        if (this.priority != fromPriority) {
            // 1周目で反対側の対象も確認し、期限を迎えたものがなければ2周目を省略する。
            if (due) {
                this.secondPassDue = true;
            }

            return false;
        }

        return due;
    }

    /**
     * 実際の照会ごとに5msの予算を確認する。保存観測は最大8件とする。
     */
    bool shouldStop(const ulong fromNow) {
        if (!this.distributed || (!this.prioritized && this.remaining == 0)) {
            return false;
        }

        this.checks++;
        ulong elapsed = GetMicrosecondCount() - this.started;
        if (this.prioritized && elapsed >= drawAuditBudgetUs) {
            this.overBudgetTick = fromNow;
            if (DrawSyncPolicy::isSlow(elapsed)) {
                this.slowTick = fromNow;
            }
        }

        if ((!this.prioritized || this.checks < this.checkLimit)
                && elapsed < drawAuditBudgetUs) {
            return false;
        }

        if (this.prioritized) {
            this.historyFirst = this.priority;
        }

        this.auditTick = fromNow;

        return true;
    }

private:
    /** 通常版で削除通知を受け取れる場合true。 */
    static bool deleteEvents;

    /** すべての保存マーカーが期限内だった場合の次回確認時刻。 */
    ulong nextMarkerTick;

    /** 今回の巡回で見つけた最も早い期限。 */
    ulong earliestTick;

    /** 削除通知が有効で、画面範囲による絞り込みのない巡回の場合true。 */
    bool trackDeadline;

    /** 分散存在確認を再開する位置。 */
    int auditIndex;

    /** 優先要素を次に調べる位置。 */
    int priorityIndex;

    /** 時間切れの際にもう一方の巡回を先に進める。 */
    bool historyFirst;

    /** 前回の分散存在確認時刻（ミリ秒）。 */
    ulong auditTick;

    /** 保存観測の巡回で大きな同期待ちが発生した時刻。 */
    ulong slowTick;

    /** 保存観測の確認が時間予算に達した直近の時刻。 */
    ulong overBudgetTick;

    /** 今回の保存観測の最大照会件数。 */
    int checkLimit;

    /** 所有配列の件数。 */
    int count;

    /** 今回の残り候補数。 */
    int remaining;

    /** 実際の照会件数。 */
    int checks;

    /** 分散巡回開始時刻（マイクロ秒）。 */
    ulong started;

    /** 時間制限を使う場合true。 */
    bool distributed;

    /** 保存観測の二巡方式の場合true。 */
    bool prioritized;

    /** 今回の候補が優先要素の場合true。 */
    bool priority;

    /** 逆順で調べるグループに確認期限を迎えた対象があるか。 */
    bool secondPassDue;

    /**
     * 大幅な遅延後は休止明けに通常の1/4、予算超過後は半分の件数で確認する。
     */
    int markerLimit(const ulong fromNow) {
        if (this.slowTick > 0 && fromNow - this.slowTick < drawAuditSlowPauseMs * 2) {
            if (deleteEvents) {
                return 1;
            }

            return drawAuditMarkerChecks / 4;
        }

        if (this.overBudgetTick > 0) {
            if (deleteEvents) {
                return drawAuditMarkerChecks / 4;
            }

            return drawAuditMarkerChecks / 2;
        }

        return drawAuditMarkerChecks;
    }

    /**
     * 直近と過去の巡回位置を独立して進める。配列縮小で範囲を外れた場合は各巡回の開始位置へ戻す。
     */
    int nextAuditIndex(const bool fromPriority, const int fromCount) {
        if (fromPriority) {
            if (this.priorityIndex >= fromCount) {
                this.priorityIndex = 0;
            }

            // 初回に末尾の状態表示・直近マーカーから確認し、次回は未確認の位置から続ける。
            return fromCount - 1 - this.priorityIndex++;
        }

        if (this.auditIndex >= fromCount) {
            this.auditIndex = 0;
        }

        return this.auditIndex++;
    }
};

bool DrawObjectAuditSchedule::deleteEvents = false;

#endif // MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH
