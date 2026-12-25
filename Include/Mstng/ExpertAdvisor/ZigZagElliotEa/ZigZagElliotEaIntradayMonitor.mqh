//+------------------------------------------------------------------+
//|                                ZigZagElliotEaIntradayMonitor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_MONITOR_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_MONITOR_MQH

#include <MstngEaCommon\Runtime\EaMonitorState.mqh>

/**
 * M5・M15の全通貨巡回で実行した分析時間と監視状態を集計する。
 */
class ZigZagElliotEaIntradayMonitor {
public:
    /**
     * 親Controllerの生成時に計測を開始する。
     */
    ZigZagElliotEaIntradayMonitor() {
        this.analysisCount = 0;
        this.lastAnalysisMicros = 0;
        this.maxAnalysisMicros = 0;
    }

    /**
     * 実行した候補だけを対象に件数・直近時間・最大時間を更新する。
     */
    void recordAnalysisDuration(const ulong fromStarted) {
        this.lastAnalysisMicros = GetMicrosecondCount() - fromStarted;
        this.analysisCount++;
        if (this.lastAnalysisMicros > this.maxAnalysisMicros) {
            this.maxAnalysisMicros = this.lastAnalysisMicros;
        }
    }

    /**
     * 前回の分析までの計測値を監視情報に反映する。
     */
    void fillTiming(EaMonitorState &fromState) const {
        fromState.analysisCount = this.analysisCount;
        fromState.lastAnalysisMicros = this.lastAnalysisMicros;
        fromState.maxAnalysisMicros = this.maxAnalysisMicros;
    }

    /**
     * 通貨ごとの履歴準備、稼働区分、取引有無を独立して集計する。
     */
    void collectSymbolState(const bool fromHistoryReady, const bool fromStopped, const bool fromPreparing,
            const bool fromActive, EaMonitorState &fromState) const {
        if (fromHistoryReady) {
            fromState.historyReadyCount++;
        }

        if (fromStopped) {
            fromState.stoppedCount++;
        } else if (fromPreparing || !fromHistoryReady) {
            fromState.preparingCount++;
        } else {
            fromState.watchingCount++;
        }

        if (fromActive) {
            fromState.activeTradeCount++;
        }
    }

private:
    /** 分析・準備の巡回件数。 */
    ulong analysisCount;

    /** 直近の分析・準備時間。 */
    ulong lastAnalysisMicros;

    /** 最長の分析・準備時間。 */
    ulong maxAnalysisMicros;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_INTRADAY_MONITOR_MQH
