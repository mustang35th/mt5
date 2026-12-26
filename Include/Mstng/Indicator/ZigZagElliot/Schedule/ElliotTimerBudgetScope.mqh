//+------------------------------------------------------------------+
//|                                       ElliotTimerBudgetScope.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIMER_BUDGET_SCOPE_MQH
#define MSTNG_ELLIOT_TIMER_BUDGET_SCOPE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Observation\MarkerProjectionSchedule.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * タイマー1回の存在確認と、通常更新時だけの同期遅延検出の有効期間を管理する。
 * 計測を無効にした場合も定期確認の上限は維持する。
 */
class ElliotTimerBudgetScope {
public:
    /**
     * 表示変更だけを処理する回は、通常更新の同期遅延検出を開始しない。
     */
    ElliotTimerBudgetScope(const bool fromUpdateDue) {
        this.updateDue = fromUpdateDue;
        MarkerProjectionSchedule::setTimer(!Util::isStrategyTester());
        DrawWorkload::setMarkerTimer(true);
        DrawAuditBudget::setActive(true);
        if (this.updateDue) {
            DrawSyncTiming::setTimerBudgetActive(true);
        }
    }

    /**
     * 途中で処理を終えた場合も開始と逆の順で解除する。
     */
    ~ElliotTimerBudgetScope() {
        if (this.updateDue) {
            DrawSyncTiming::setTimerBudgetActive(false);
        }

        DrawAuditBudget::setActive(false);
        DrawWorkload::setMarkerTimer(false);
        MarkerProjectionSchedule::setTimer(false);
    }

private:
    /** 通常のタイマー更新を含む場合true。 */
    bool updateDue;
};

#endif // MSTNG_ELLIOT_TIMER_BUDGET_SCOPE_MQH
