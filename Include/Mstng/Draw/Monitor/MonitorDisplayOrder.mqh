//+------------------------------------------------------------------+
//|                                          MonitorDisplayOrder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_DISPLAY_ORDER_MQH
#define MSTNG_MONITOR_DISPLAY_ORDER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorSort.mqh>

/**
 * 一覧の有効な監視対象を集計し、監視側の巡回順を変えずに表示用の索引を作成する。
 */
struct MonitorDisplayOrder {
    /** 表示位置に対応する監視対象の索引。 */
    int indexes[];

    /** 有効な監視対象数。 */
    int stateCount;

    /** 監視開始後に確認した通貨数。 */
    int confirmedCount;

    /** 前回足の表示を含むENTRY件数。 */
    int entryCount;

    /**
     * 判定済み・ENTRYの件数を集計し、同順位の通貨は元の順序を維持する。
     */
    void prepare(CArrayObj &fromStates, const ZigZagElliotMonitorSort &fromSortOrder,
            const datetime fromTargetBarTime) {
        this.stateCount = 0;
        this.confirmedCount = 0;
        this.entryCount = 0;

        int totalCount = fromStates.Total();
        if (ArrayResize(this.indexes, totalCount) != totalCount) {
            return;
        }

        for (int i = 0; i < totalCount; i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(i);
            if (state == NULL) {
                continue;
            }

            this.indexes[this.stateCount] = i;
            this.stateCount++;
            if (state.result.completed || state.baselineReady) {
                this.confirmedCount++;
            }

            if (state.result.status == ZIGZAG_MONITOR_ENTRY) {
                this.entryCount++;
            }
        }

        for (int i = 1; i < this.stateCount; i++) {
            int currentIndex = this.indexes[i];
            ZigZagElliotMonitorSymbolState *current = fromStates.At(currentIndex);
            int j = i - 1;
            while (j >= 0) {
                ZigZagElliotMonitorSymbolState *previous = fromStates.At(this.indexes[j]);
                if (!fromSortOrder.comesBefore(*current, *previous, fromTargetBarTime)) {
                    break;
                }

                this.indexes[j + 1] = this.indexes[j];
                j--;
            }

            this.indexes[j + 1] = currentIndex;
        }
    }
};

#endif // MSTNG_MONITOR_DISPLAY_ORDER_MQH
