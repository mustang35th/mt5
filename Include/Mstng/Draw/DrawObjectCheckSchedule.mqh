//+------------------------------------------------------------------+
//|                                      DrawObjectCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
#define MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH

/**
 * 波動オブジェクトとZigZag線の消失確認を描画順の添字で分散する。
 * 描画ごとに前回から経過した5秒枠だけを対象とし、60秒で一巡する。
 */
class DrawObjectCheckSchedule {
public:
    /**
     * 時計の巻戻りと一巡以上の経過時は全組を一度だけ確認する。
     */
    DrawObjectCheckSchedule(const ulong fromPrevious, const ulong fromNow) {
        const ulong slotMillis = 5000;
        this.groupCount = 12;
        ulong previousSlot = fromPrevious / slotMillis;
        ulong currentSlot = fromNow / slotMillis;
        this.firstGroup = (int)(previousSlot % (ulong)this.groupCount);
        this.dueGroups = this.groupCount;
        if (fromNow >= fromPrevious && currentSlot - previousSlot < (ulong)this.groupCount) {
            this.dueGroups = (int)(currentSlot - previousSlot);
        }
    }

    /**
     * 今回の描画で存在確認が必要な添字ならtrue。
     */
    bool isDue(const int fromIndex) {
        return this.dueGroups > 0
            && (fromIndex + this.groupCount - this.firstGroup) % this.groupCount < this.dueGroups;
    }

private:
    /** 1周期の組数。 */
    int groupCount;

    /** 今回の確認を始める組。 */
    int firstGroup;

    /** 今回確認する組数。 */
    int dueGroups;
};

#endif // MSTNG_DRAW_OBJECT_CHECK_SCHEDULE_MQH
