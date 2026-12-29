//+------------------------------------------------------------------+
//|                                              DrawAuditBudget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_AUDIT_BUDGET_MQH
#define MSTNG_DRAW_AUDIT_BUDGET_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 通常版のタイマー内で、定期的な存在確認の同期待ち時間を合算する。
 * 延期開始は描画担当ごとに保持し、混雑が続いても確認を再開する。
 */
class DrawAuditBudget {
public:
    /**
     * 初回の延期は未発生として扱う。
     */
    DrawAuditBudget() {
        this.deferredAt = 0;
    }

    /**
     * タイマーの描画処理開始・終了時に合計を初期化する。
     */
    static void setActive(const bool fromActive) {
        active = fromActive;
        spentUs = 0;
        deferredInTimer = false;
        limitUs = drawAuditBudgetUs;
        if (active && costlyAt > 0) {
            ulong now = GetMicrosecondCount();
            if (now >= costlyAt && now - costlyAt < drawAuditCooldownUs) {
                limitUs = drawAuditReducedUs;
                DrawWorkload::recordCheck(auditReducedTimers);
            } else {
                costlyAt = 0;
            }
        }
    }

    /**
     * 上限到達後も、同じ担当の延期が再試行間隔に達したら1件だけ確認する。
     */
    bool allow(const ulong fromNowMs, const ENUM_DRAW_CHECK_DETAIL fromPart = auditPanelDeferred) {
        if (this.canCheck(fromNowMs)) {
            this.resume(fromNowMs);

            return true;
        }

        this.defer(fromNowMs, fromPart);

        return false;
    }

    /**
     * 既存要素の定期確認だけを合算し、初回・障害復旧は制限しない。
     */
    static int find(const long fromChart, const string fromName, const bool fromPeriodic) {
        if (!fromPeriodic) {
            return DrawSyncTiming::findObject(fromChart, fromName);
        }

        if (!active) {
            return DrawSyncTiming::findObject(fromChart, fromName, workloadAuditFind);
        }

        ulong started = GetMicrosecondCount();
        int result = DrawSyncTiming::findObject(fromChart, fromName, workloadAuditFind);
        ulong ended = GetMicrosecondCount();
        if (ended >= started) {
            ulong elapsed = ended - started;
            spentUs += elapsed;
            if (elapsed >= drawAuditCostlyUs) {
                costlyAt = ended;
                if (limitUs == drawAuditBudgetUs) {
                    limitUs = drawAuditReducedUs;
                    DrawWorkload::recordCheck(auditReducedTimers);
                }
            }
        }

        return result;
    }

private:
    /** 共有制限の有効状態。 */
    static bool active;

    /** このタイマーの定期確認に使用できる時間。 */
    static ulong limitUs;

    /** 直近で時間のかかった定期照会の終了時刻。 */
    static ulong costlyAt;

    /** 対象の存在確認に費やした合計マイクロ秒。 */
    static ulong spentUs;

    /** 同一タイマー内の複数の延期を1回にまとめる。 */
    static bool deferredInTimer;

    /** 担当内で最初に延期した時刻（ミリ秒）。 */
    ulong deferredAt;

    /**
     * 共有上限に達した後は、担当ごとの再試行期限または時計の巻き戻りで確認を許可する。
     */
    bool canCheck(const ulong fromNowMs) const {
        // 未確認のままになるのを防ぐため、既存の再開期限と時計逆行を優先する。
        if (!active || (this.deferredAt > 0
                && (fromNowMs < this.deferredAt || fromNowMs - this.deferredAt >= drawAuditDeferredRetryMs))) {
            return true;
        }

        // 同期待ちが続く背面チャートでは定期確認だけを延期する。上の再開期限と削除通知は優先する。
        if (limitUs == drawAuditReducedUs && (DrawChartActivity::behind() || DrawChartActivity::minimized())) {
            DrawWorkload::recordCheck(auditBackgroundDeferred);

            return false;
        }

        return spentUs < limitUs && !DrawSyncTiming::waitReached(20000)
            && DrawSyncTiming::pendingCommandCount() < drawAuditWriteBurst;
    }

    /**
     * 担当が初めて延期した時刻を保持し、同一タイマー内の延期回数を区別して記録する。
     */
    void defer(const ulong fromNowMs, const ENUM_DRAW_CHECK_DETAIL fromPart) {
        if (this.deferredAt == 0) {
            this.deferredAt = fromNowMs;
            DrawSyncTiming::recordSyncDeferral();
        }

        DrawWorkload::recordAuditDeferred(fromPart, !deferredInTimer, fromNowMs - this.deferredAt);
        deferredInTimer = true;
    }

    /**
     * 正常に経過した待機時間だけを集計し、担当の延期を解除する。
     */
    void resume(const ulong fromNowMs) {
        if (this.deferredAt > 0 && fromNowMs >= this.deferredAt) {
            DrawWorkload::recordAuditResume(fromNowMs - this.deferredAt);
        }

        this.deferredAt = 0;
    }
};

bool DrawAuditBudget::active = false;
ulong DrawAuditBudget::spentUs = 0;
ulong DrawAuditBudget::limitUs = drawAuditBudgetUs;
ulong DrawAuditBudget::costlyAt = 0;
bool DrawAuditBudget::deferredInTimer = false;

#endif // MSTNG_DRAW_AUDIT_BUDGET_MQH
