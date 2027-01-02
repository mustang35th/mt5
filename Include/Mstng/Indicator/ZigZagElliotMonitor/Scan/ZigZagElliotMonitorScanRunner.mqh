//+------------------------------------------------------------------+
//|                                ZigZagElliotMonitorScanRunner.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SCAN_RUNNER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SCAN_RUNNER_MQH

#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluationObserver.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorScanCycle.mqh>

/**
 * 同じ監視足の間だけ走査し、時間制限または重い分析の後で次回へ引き継ぐ。
 * 個別の判定結果反映と通知は派生クラスに任せる。
 */
class ZigZagElliotMonitorScanRunner : public ZigZagElliotMonitorEvaluationObserver {
protected:
    /** 巡回位置・時間制限・分析件数の担当。 */
    ZigZagElliotMonitorScanCycle scanCycle;

    /**
     * @return 今回の巡回で結果を反映した通貨があればtrue。
     */
    bool runScan(const int fromTotal, const ulong fromStartedTick, const datetime fromBarTime) {
        bool changed = false;
        this.scanCycle.begin(fromTotal, fromStartedTick);
        while (fromBarTime == ZigZagElliotMonitorProgress::getCurrentBarTime()) {
            int index = this.scanCycle.takeNext();
            if (index < 0) {
                break;
            }

            if (this.evaluateSymbol(index)) {
                changed = true;
            }
        }

        return changed;
    }

    /**
     * 1通貨の確認と反映を行い、分析開始の有無を巡回位置の管理へ伝える。
     */
    virtual bool evaluateSymbol(const int fromIndex) = 0;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SCAN_RUNNER_MQH
