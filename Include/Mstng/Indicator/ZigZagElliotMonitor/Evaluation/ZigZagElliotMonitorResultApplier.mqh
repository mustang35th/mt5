//+------------------------------------------------------------------+
//|                             ZigZagElliotMonitorResultApplier.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_RESULT_APPLIER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_RESULT_APPLIER_MQH

#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorNotification.mqh>

/**
 * 判定済みの結果を通貨状態と進捗に反映し、初回ENTRYを通知する。
 */
class ZigZagElliotMonitorResultApplier {
public:
    /**
     * 判定結果の表示に必要な状態を記録し、通知が必要な場合trueを返す。
     */
    static bool apply(ZigZagElliotMonitorSymbolState &fromState, const ZigZagElliotMonitorResult &fromResult,
            ZigZagElliotMonitorProgress &fromProgress) {
        fromProgress.activeSymbol = "";
        fromProgress.lastSymbol = fromState.canonicalSymbolName;
        fromProgress.lastDurationMs = fromResult.durationMs;
        fromState.result = fromResult;
        fromState.displayDirty = true;
        if (fromResult.completed) {
            fromState.baselineReady = true;
        }

        if (fromResult.status != ZIGZAG_MONITOR_ENTRY) {
            return false;
        }

        fromState.lastEntryTime = fromResult.evaluatedAtSrv;
        fromState.lastEntryIsBuy = fromResult.isBuy;

        return true;
    }

    /**
     * 一覧の先行更新後に通知し、チャート選定までの状態を反映する。
     */
    static void notifyEntry(ZigZagElliotMonitorSymbolState &fromState, const ENUM_ZIGZAG_MONITOR_NOTIFY fromMode,
            const bool fromGmo, const bool fromAutoOpen) {
        ZigZagElliotMonitorNotification::notify(fromMode, fromState.canonicalSymbolName, fromGmo, fromState.result);
        if (fromAutoOpen) {
            fromState.chartStatus.set(ZIGZAG_MONITOR_CHART_WAIT);
        } else {
            fromState.chartStatus.set(ZIGZAG_MONITOR_CHART_OFF);
        }

        fromState.displayDirty = true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_RESULT_APPLIER_MQH
