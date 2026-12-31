//+------------------------------------------------------------------+
//|                                    ElliotCorrectionResources.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CORRECTION_RESOURCES_MQH
#define MSTNG_ELLIOT_CORRECTION_RESOURCES_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 補正分析の所有者が破棄する作業領域だけを解放する。
 */
class ElliotCorrectionResources {
public:
    /**
     * 補正分析を破棄して二重解放を防ぐ。
     */
    static void release(ElliotAll *&fromCorrected) {
        if (fromCorrected != NULL) {
            delete fromCorrected;
            fromCorrected = NULL;
        }
    }

    /**
     * 判定用に保持した分析結果とその補正時間足を同時に解除する。
     */
    static void reset(ElliotAll *&fromCorrected, ENUM_TIMEFRAMES &fromTimeFrame) {
        release(fromCorrected);
        fromTimeFrame = PERIOD_CURRENT;
    }
};

#endif // MSTNG_ELLIOT_CORRECTION_RESOURCES_MQH
