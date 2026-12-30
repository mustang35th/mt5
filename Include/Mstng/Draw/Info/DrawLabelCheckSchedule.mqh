//+------------------------------------------------------------------+
//|                                       DrawLabelCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH

#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>

/**
 * 情報欄の確認間隔と負荷制限を管理する。対象のグループや優先順は呼出元で選択する。
 */
class DrawLabelCheckSchedule {
public:
    /**
     * 通常版で削除通知を有効にした場合だけ固定ラベルの再確認を減らす。
     */
    static void setDeleteEvents(const bool fromEnabled) {
        deleteEvents = fromEnabled;
    }

    /**
     * 通知を取りこぼした場合にも定期的に再確認する。
     */
    static ulong fixedInterval(const ulong fromDefault) {
        if (deleteEvents) {
            return 180000;
        }

        return fromDefault;
    }

    /**
     * 削除通知付きで安定した時刻・価格欄だけ、補完確認の間隔を前面で3倍、背面で6倍にする。
     */
    static ulong valueInterval(const ulong fromDefault) {
        if (deleteEvents) {
            if (DrawChartActivity::behind() || DrawChartActivity::minimized()) {
                return fromDefault * 6;
            }

            return fromDefault * 3;
        }

        return fromDefault;
    }

    /**
     * 未作成または時計の巻き戻り時は巡回順にかかわらず確認する。
     */
    bool due(const ulong fromNow, const ulong fromLast, const bool fromReady,
            const bool fromInGroup = true, const bool fromStable = false, const ulong fromStableInterval = 15000) {
        if (!fromReady || fromNow < fromLast) {
            return true;
        }

        ulong interval = 5000;
        if (fromStable) {
            interval = fromStableInterval;
        }

        return fromInGroup && fromNow - fromLast >= interval;
    }

    /**
     * 定期確認だけを延期対象とし、実際に照合する場合に限り前回時刻を更新する。
     */
    bool begin(const ulong fromNow, const bool fromPeriodic, ulong &fromLast) {
        if (fromPeriodic && !this.auditBudget.allow(fromNow, auditInfoDeferred)) {
            return false;
        }

        fromLast = fromNow;

        return true;
    }

private:
    /** このインジケーターでチャートの削除通知を受け取る場合true。 */
    static bool deleteEvents;

    /** 情報欄ごとに保持する確認の延期状態。 */
    DrawAuditBudget auditBudget;
};

bool DrawLabelCheckSchedule::deleteEvents = false;

#endif // MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH
