//+------------------------------------------------------------------+
//|                                       DrawLabelCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH

#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>

/**
 * 情報欄の確認間隔と負荷制限を管理する。対象のグループや優先順は呼出元で選択する。
 */
class DrawLabelCheckSchedule {
public:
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
        if (fromPeriodic && !this.auditBudget.allow(fromNow)) {
            return false;
        }

        fromLast = fromNow;

        return true;
    }

private:
    /** 情報欄ごとに保持する確認の延期状態。 */
    DrawAuditBudget auditBudget;
};

#endif // MSTNG_DRAW_LABEL_CHECK_SCHEDULE_MQH
