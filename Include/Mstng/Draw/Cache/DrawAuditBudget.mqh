//+------------------------------------------------------------------+
//|                                              DrawAuditBudget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_AUDIT_BUDGET_MQH
#define MSTNG_DRAW_AUDIT_BUDGET_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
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
    }

    /**
     * 上限到達後も、同じ担当の延期が再試行間隔に達したら1件だけ確認する。
     */
    bool allow(const ulong fromNowMs, const ENUM_DRAW_CHECK_DETAIL fromPart = auditPanelDeferred) {
        if (!active || spentUs < drawAuditBudgetUs || (this.deferredAt > 0
                && (fromNowMs < this.deferredAt || fromNowMs - this.deferredAt >= drawAuditDeferredRetryMs))) {
            if (this.deferredAt > 0 && fromNowMs >= this.deferredAt) {
                DrawWorkload::recordAuditResume(fromNowMs - this.deferredAt);
            }

            this.deferredAt = 0;

            return true;
        }

        if (this.deferredAt == 0) {
            this.deferredAt = fromNowMs;
            DrawSyncTiming::recordSyncDeferral();
        }

        DrawWorkload::recordAuditDeferred(fromPart, !deferredInTimer, fromNowMs - this.deferredAt);
        deferredInTimer = true;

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
            spentUs += ended - started;
        }

        return result;
    }

private:
    /** 共有制限の有効状態。 */
    static bool active;

    /** 対象の存在確認に費やした合計マイクロ秒。 */
    static ulong spentUs;

    /** 同一タイマー内の複数の延期を1回にまとめる。 */
    static bool deferredInTimer;

    /** 担当内で最初に延期した時刻（ミリ秒）。 */
    ulong deferredAt;
};

bool DrawAuditBudget::active = false;
ulong DrawAuditBudget::spentUs = 0;
bool DrawAuditBudget::deferredInTimer = false;

#endif // MSTNG_DRAW_AUDIT_BUDGET_MQH
