//+------------------------------------------------------------------+
//|                                        ElliotAuxiliaryTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_AUXILIARY_TIMING_MQH
#define MSTNG_ZZE_ELLIOT_AUXILIARY_TIMING_MQH

#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\SlowOperationTimingStats.mqh>

/**
 * 補助表示が計測した時間をチャートの遅延診断と処理時間表示へ渡す。
 */
interface ElliotAuxiliaryTiming {
    /**
     * 更新を省略した回も遅延診断に含める。
     */
    void recordSlowOperation(SlowOperationTimingStage fromStage, ulong fromElapsedMicroseconds);

    /**
     * 実際に更新した項目の所要時間・成否・表示状態を記録する。
     */
    void recordProcessingTime(const ProcessingTimeMetric fromIndex, ulong fromElapsedMicroseconds,
            bool fromSucceeded, string fromState);
};

#endif // MSTNG_ZZE_ELLIOT_AUXILIARY_TIMING_MQH
