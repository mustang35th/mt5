//+------------------------------------------------------------------+
//|                             ZigZagElliotChartEventController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_CHART_EVENT_CONTROLLER_MQH
#define MSTNG_ZIGZAG_ELLIOT_CHART_EVENT_CONTROLLER_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartRedrawSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotLayerController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetailScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>

/**
 * 通常版の画面操作を振り分け、描画順と更新の保留を管理する。
 * 参照先はイベント内だけで使用し、分析・タイマー・DB接続の状態は持たない。
 */
class ZigZagElliotChartEventController {
public:
    /**
     * 表示範囲の変更を集約する。
     * @return タイマーが使えず、呼出側で即時に再描画する場合true。
     */
    static bool requestChartChange(ElliotChartRedrawSchedule &fromSchedule, const bool fromBatchingEnabled) {
        if (!fromBatchingEnabled) {
            return true;
        }

        fromSchedule.request(GetTickCount64());

        return false;
    }

    /**
     * ホバーで保存パネルの待機期限を延長しない。
     */
    static void processMouseMove(ZigZagElliotRankDeltaBandController &fromBand,
            ZigZagElliotSavedDisplays &fromSaved, const int fromMouseX, const int fromMouseY) {
        fromBand.onMouseMove(fromMouseX, fromMouseY);
        fromSaved.onMouseMove(fromMouseX, fromMouseY);
    }

    /**
     * 削除時の名前を各描画担当に渡す。所有の判定と次回の復旧は各担当に任せる。
     */
    static void processObjectDelete(const string fromObjectName, ZigZagElliotSavedDisplays &fromSaved,
            DrawElliotPanel *fromPanel, ElliotChartController *fromChart, CurrencyStrengthPairRankController *fromStrength) {
        fromSaved.noticeMarkerDeletion(fromObjectName);
        if (fromPanel != NULL) {
            fromPanel.noticePanelDeletion(fromObjectName);
        }

        if (fromChart != NULL) {
            fromChart.noticeAxisDeletion(fromObjectName);
            fromChart.noticeTimingDeletion(fromObjectName);
            fromChart.noticeWaveDeletion(fromObjectName);
        }

        if (fromStrength != NULL) {
            fromStrength.noticeRankDeletion(fromObjectName);
        }
    }

    /**
     * パネル・保存マーカーを通常ボタンより優先する。
     * @return 保存パネルの操作時刻を更新する場合true。
     */
    static bool processObjectClick(const string fromObjectName, ZigZagElliotSavedDisplays &fromSaved,
            ZigZagElliotObjectCleanup &fromCleanup, DrawElliotPanel *fromPanel, ElliotChartController *fromChart,
            ElliotAnalysisController *fromAnalysis, CurrencyStrengthPairRankController *fromStrength) {
        if (fromSaved.handlePanelClick(fromObjectName, fromPanel, fromChart)) {
            return true;
        }

        fromSaved.cleanupIfPending(fromCleanup, fromPanel);
        if (fromChart == NULL || fromAnalysis == NULL) {
            return false;
        }

        ElliotAll *elliotAll = fromAnalysis.getElliotAll();
        ulong startMicroseconds = fromChart.startSlowOperation();
        if (fromChart.onObjectClick(fromObjectName, elliotAll)) {
            completeRedraw(fromChart, fromStrength, fromSaved, fromPanel);
        }

        fromChart.completeSlowOperation(stageChartEvent, startMicroseconds);

        return false;
    }

    /**
     * 保存表示の更新後、順位帯・通貨強弱・波動・固定パネルの順に反映する。
     * @return 波動の再描画を同じタイマーの分析に任せた場合true。
     */
    static bool processChartChange(const bool fromDeferWaves, ZigZagElliotRankDeltaBandController &fromBand,
            ElliotChartRedrawSchedule &fromSchedule, ZigZagElliotSavedDisplays &fromSaved, DrawElliotPanel *fromPanel,
            ElliotChartController *fromChart, ElliotAnalysisController *fromAnalysis,
            CurrencyStrengthPairRankController *fromStrength) {
        if (fromChart == NULL || fromAnalysis == NULL) {
            return false;
        }

        ulong startMicroseconds = fromChart.startSlowOperation();
        ulong phaseStarted = DrawSyncTiming::startPhase();
        ZigZagElliotStrengthBatch strengthBatch(fromStrength, fromChart);
        {
            ElliotUpdateDetailScope timing(detailChangePrepare);
            ZigZagElliotLayerController::prepareChartChange(fromBand, fromSchedule.isPending(),
                fromStrength);
        }

        DrawSyncTiming::markPhase(syncChangePrepare, phaseStarted);

        bool needsRedraw = fromChart.onChartChange(fromAnalysis.getElliotAll(), fromDeferWaves);
        DrawSyncTiming::markPhase(syncChangeWave, phaseStarted);

        {
            ElliotUpdateDetailScope timing(detailChangeLayers);
            bool restoreLayers = fromSaved.restoreFixedLayers(needsRedraw, fromStrength, fromPanel);
            strengthBatch.finish(restoreLayers);
        }

        DrawSyncTiming::markPhase(syncChangeLayers, phaseStarted);
        fromChart.completeSlowOperation(stageChartEvent, startMicroseconds);

        return fromDeferWaves && needsRedraw;
    }

    /**
     * 分析失敗で復帰した直前の波動を描き、保存表示とパネルを元の順に重ねる。
     * この描画時間を分析本体ではなく画面変更の計測区間に戻す。
     */
    static void redrawRecoveredWaves(ElliotChartController *fromChart, ElliotAnalysisController *fromAnalysis,
            CurrencyStrengthPairRankController *fromStrength, ZigZagElliotSavedDisplays &fromSaved,
            DrawElliotPanel *fromPanel, ZigZagElliotEventTiming &fromTiming) {
        fromTiming.markTimer(timerUpdate);
        {
            ElliotUpdateDetailScope timing(detailChangeWaves);
            fromChart.redrawDeferredWaves(fromAnalysis.getElliotAll());
        }

        {
            ElliotUpdateDetailScope timing(detailChangeLayers);
            completeRedraw(fromChart, fromStrength, fromSaved, fromPanel);
        }

        fromTiming.markTimer(timerChartChange);
    }

    /**
     * チャート操作と定期更新で固定パネルを同じ順序で最前面へ戻す。
     */
    static void completeRedraw(ElliotChartController *fromChart, CurrencyStrengthPairRankController *fromStrength,
            ZigZagElliotSavedDisplays &fromSaved, DrawElliotPanel *fromPanel) {
        ZigZagElliotStrengthBatch strengthBatch(fromStrength, fromChart);

        fromSaved.restoreFixedLayers(true, fromStrength, fromPanel);
        strengthBatch.finish(true);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_CHART_EVENT_CONTROLLER_MQH
