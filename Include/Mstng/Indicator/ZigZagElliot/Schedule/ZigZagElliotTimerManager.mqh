//+------------------------------------------------------------------+
//|                                     ZigZagElliotTimerManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_TIMER_MANAGER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_TIMER_MANAGER_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 通常版のタイマー登録・解除と画面変更の集約可否を管理する。
 * 分析と再描画の実行時刻はそれぞれのスケジュールで管理する。
 */
class ZigZagElliotTimerManager {
public:
    /**
     * タイマー登録前は画面変更を即時に処理する。
     */
    ZigZagElliotTimerManager() {
        this.batchingEnabled = false;
    }

    /**
     * 通常チャートはミリ秒タイマーを優先し、失敗時だけ秒タイマーへ切り替える。
     * テスターはビジュアル表示で自動復帰が有効な場合だけ秒タイマーを登録する。
     *
     * @return 登録成功または登録不要なら空文字列、失敗ならログ用の理由。
     */
    string start(const bool fromTimerMode, const int fromAutoReturnSeconds,
            ElliotAnalysisSchedule &fromAnalysis, ElliotChartRedrawSchedule &fromRedraw) {
        this.batchingEnabled = false;
        DrawSyncPolicy::setAnalysisSlot(-1, ZZE_SLOT_SECONDS);
        if (fromTimerMode) {
            fromAnalysis.reset(ZZE_TIMER_SECONDS);
            string terminalPath = TerminalInfoString(TERMINAL_DATA_PATH);
            long chartId = ChartID();
            fromAnalysis.setLiveSlot(terminalPath, chartId);
            DrawSyncPolicy::setAnalysisSlot(fromAnalysis.getLiveSlot(), ZZE_SLOT_SECONDS);
            DrawSyncPolicy::setDisplayShift(terminalPath, chartId);
            fromRedraw.reset(GetTickCount64());
            this.batchingEnabled = EventSetMillisecondTimer(ZZE_CHART_CHANGE_MS);
            if (!this.batchingEnabled && !EventSetTimer(fromAnalysis.getIntervalSeconds())) {
                return "ZigZagElliot timer initialization failed";
            }
        } else if (MQLInfoInteger(MQL_VISUAL_MODE) && fromAutoReturnSeconds > 0
                && !EventSetTimer(ZZE_PANEL_TIMER_SECONDS)) {
            return "ZigZagElliot panel timer initialization failed";
        }

        return "";
    }

    /**
     * 初期化途中の終了も含めてタイマーと保留中の画面変更を解除する。
     */
    void stop(ElliotChartRedrawSchedule &fromRedraw) {
        EventKillTimer();
        this.batchingEnabled = false;
        fromRedraw.reset(0);
    }

    /**
     * 通常チャートで画面変更を次のタイマーまで保留できる場合true。
     */
    bool isBatchingEnabled() {
        return this.batchingEnabled;
    }

private:
    /** ミリ秒タイマーの登録に成功した場合true。 */
    bool batchingEnabled;
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_TIMER_MANAGER_MQH
