//+------------------------------------------------------------------+
//|                                      DrawObjectAuditSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 既存オブジェクトの通常巡回と保存観測の状態欄の確認間隔を管理する。
 * 所有配列やチャートを操作せず、確認する位置と処理を止める時点を決める。
 */
class DrawObjectAuditSchedule {
public:
    /**
     * 通常版でチャートの削除通知を受け取れる場合だけ、状態欄の定期確認を減らす。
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
        this.statusChecks = 0;
        this.auditIndex = 0;
        this.auditTick = 0;
    }

    /**
     * 配列を詰める前の通常巡回位置を返す。
     */
    int position() { return this.auditIndex; }

    /**
     * 共有上限で未確認の要素を次回の同じ巡回で再試行する。
     */
    void retryCurrent() {
        this.auditIndex--;
    }

    /**
     * 削除件数を差し引いた位置に通常巡回を合わせる。
     */
    void resumeAt(const int fromIndex) {
        this.auditIndex = fromIndex;
    }

    /**
     * 分散確認では一巡の件数と実行間隔を制限する。
     */
    bool begin(const int fromCount, const ulong fromNow, const bool fromDistributed) {
        this.count = fromCount;
        this.distributed = fromDistributed;
        this.remaining = fromCount;
        if (!fromDistributed) {
            return true;
        }

        if (this.auditTick > 0 && fromNow >= this.auditTick) {
            ulong elapsed = fromNow - this.auditTick;
            if (elapsed < drawAuditMinimumMs) {
                return false;
            }
        }

        if (fromCount > drawAuditNormalThreshold) {
            this.auditTick = fromNow;
            this.remaining = (fromCount + drawAuditNormalGroups - 1) / drawAuditNormalGroups;
        }

        this.started = GetMicrosecondCount();

        return true;
    }

    /**
     * 通常巡回の次の確認位置を返す。
     */
    int nextIndex() {
        if (this.remaining <= 0) {
            return -1;
        }

        this.remaining--;
        if (this.auditIndex >= this.count) {
            this.auditIndex = 0;
        }

        return this.auditIndex++;
    }

    /**
     * 通常巡回と個別確保で同じ確認間隔を使用する。
     */
    bool isFresh(const int fromIndex, const ulong fromNow, const ulong fromLast, const int fromExtraMs = 0) {
        ulong interval = (ulong)(drawAuditNormalMs + fromExtraMs + fromIndex % drawAuditNormalSlots * drawAuditNormalStepMs);
        if (deleteEvents && fromExtraMs >= drawAuditQuietPanelButtonMs && fromLast > 0) {
            // 安定した保存線とパネルは背面だけ再照合を延ばす。形成中の線は通常間隔を維持する。
            if (DrawChartActivity::isBackground() && interval < drawAuditStableBackgroundMs) {
                interval = drawAuditStableBackgroundMs;
            }

            return !DrawSyncPolicy::auditDue(fromNow, fromLast, interval, 2);
        }

        return fromNow >= fromLast && fromNow - fromLast < interval;
    }

    /**
     * 削除通知を受け取れる静止中または背面のパネルだけ、ボタン・見出し・文字の追加間隔を延ばす。
     */
    int panelDelayMs(const int fromExtraMs, const bool fromQuiet) {
        bool background = DrawChartActivity::isBackground();
        if (!deleteEvents || (!fromQuiet && !background)) {
            return fromExtraMs;
        }

        int multiplier = 1;
        if (background && fromQuiet) {
            multiplier = 2;
        }

        // 独自の追加間隔を持たない表の罫線も、削除通知を優先して確認を間引く。
        if (fromExtraMs == 0) {
            return multiplier * drawAuditQuietPanelHeaderMs;
        }

        if (fromExtraMs == drawAuditPanelButtonMs) {
            return multiplier * drawAuditQuietPanelButtonMs;
        }

        if (fromExtraMs == drawAuditPanelHeaderMs) {
            return multiplier * drawAuditQuietPanelHeaderMs;
        }

        if (fromExtraMs == drawAuditPanelLabelMs) {
            return multiplier * drawAuditQuietPanelLabelMs;
        }

        return fromExtraMs;
    }

    /**
     * 保存観測の状態欄は1件だけ確認する。通知が有効で2回連続して存在すれば間隔を延ばす。
     */
    bool statusDue(const ulong fromNow, const ulong fromLast, const long fromChartId) {
        if (fromNow < fromLast) {
            return true;
        }

        ulong interval = drawAuditStatusMs;
        if (deleteEvents) {
            interval = drawAuditNotifiedStatusMs;
            if (this.statusChecks >= 2) {
                interval = drawAuditStableStatusMs;
                if (DrawChartActivity::isBackground()) {
                    interval = drawAuditBackgroundStatusMs;
                }
            }
        }

        ulong elapsed = fromNow - fromLast;

        return elapsed >= interval && (elapsed - interval >= drawAuditResumeMs
            || !DrawSyncPolicy::skipStatusSlot(fromNow, fromChartId));
    }

    /**
     * 欠落や削除通知で状態欄の確認周期を初期値に戻す。
     */
    void recordStatus(const bool fromFound) {
        if (!fromFound || !deleteEvents) {
            this.statusChecks = 0;
        } else if (this.statusChecks < 2) {
            this.statusChecks++;
        }
    }

    /**
     * 実際の照会ごとに5msの予算を確認する。
     */
    bool shouldStop(const ulong fromNow) {
        if (!this.distributed || this.remaining == 0 || GetMicrosecondCount() - this.started < drawAuditBudgetUs) {
            return false;
        }

        this.auditTick = fromNow;

        return true;
    }

private:
    /** 通常版で削除通知を受け取れる場合true。 */
    static bool deleteEvents;

    /** 状態欄を連続して確認できた回数（最大2）。 */
    int statusChecks;

    /** 分散存在確認を再開する位置。 */
    int auditIndex;

    /** 前回の分散存在確認時刻（ミリ秒）。 */
    ulong auditTick;

    /** 所有配列の件数。 */
    int count;

    /** 今回の残り候補数。 */
    int remaining;

    /** 分散巡回開始時刻（マイクロ秒）。 */
    ulong started;

    /** 時間制限を使う場合true。 */
    bool distributed;
};

bool DrawObjectAuditSchedule::deleteEvents = false;

#endif // MSTNG_DRAW_OBJECT_AUDIT_SCHEDULE_MQH
