//+------------------------------------------------------------------+
//|                                  ZigZagElliotPanelAutoReturn.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_PANEL_AUTO_RETURN_MQH
#define MSTNG_ZIGZAG_ELLIOT_PANEL_AUTO_RETURN_MQH

#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ElliotPanelIdleReturn.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotPanelInteraction.mqh>

/**
 * 保存パネルの操作と現在表示への自動復帰を管理する。
 * 無操作時間の計算はElliotPanelIdleReturnに任せ、パネルの参照は保持しない。
 */
class ZigZagElliotPanelAutoReturn {
public:
    /**
     * 終了時や現在表示への復帰時に待機を解除する。
     */
    void reset() {
        this.idle.reset();
    }

    /**
     * 操作後も保存パネルを表示している場合だけ無操作時間を起算し直す。
     */
    void recordInteraction(DrawElliotPanel *fromPanel) {
        if (this.prepare(fromPanel)) {
            this.idle.recordInteraction(GetTickCount64());
        }
    }

    /**
     * 無操作期限を過ぎても現在データが揃うまでは保存表示を残し、準備後に手動操作と同じ経路で戻す。
     */
    void restoreIfDue(DrawElliotPanel *fromPanel, const int fromSeconds,
            M5ObservationDisplayController *fromObservations, ElliotChartController *fromChart) {
        if (!this.prepare(fromPanel) || !this.idle.isDue(GetTickCount64(), fromSeconds)
                || !fromPanel.canReturnToLive()) {
            return;
        }

        ZigZagElliotDrawBatch drawBatch(fromPanel);
        ZigZagElliotPanelInteraction::returnToLive(fromPanel, fromObservations, fromChart);
        this.reset();
    }

private:
    /** 保存モードでの最終操作からの待機状態。 */
    ElliotPanelIdleReturn idle;

    /**
     * 非表示・現在表示への切替後に前の待機を持ち越さない。
     */
    bool prepare(DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL || !fromPanel.isVisible() || !fromPanel.isSavedMode()) {
            this.reset();

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_PANEL_AUTO_RETURN_MQH
