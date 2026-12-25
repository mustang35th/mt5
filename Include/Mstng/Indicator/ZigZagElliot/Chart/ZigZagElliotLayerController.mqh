//+------------------------------------------------------------------+
//|                                  ZigZagElliotLayerController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH
#define MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotRankDeltaBandController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetailScope.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * チャート変更時と波動描画後の表示順序を管理する。
 * 表示先は呼出時だけ参照し、描画の一括反映は呼出元で行う。
 */
class ZigZagElliotLayerController {
public:
    /**
     * 保存観測の更新後、波動の再配置に先立って順位帯と通貨強弱の位置を合わせる。
     */
    static void prepareChartChange(ZigZagElliotRankDeltaBandController &fromBand,
            const bool fromPending, CurrencyStrengthPairRankController *fromStrength) {
        fromBand.draw(fromPending);
        if (fromStrength != NULL) {
            fromStrength.reposition();
        }
    }

    /**
     * 波動・保存マーカーの配置を維持した場合はアラートの追加時だけ前面順を復元する。
     * @param fromKeptView 保存マーカーの配置を今回の画面変更で照合して維持した場合true。
     * @return 固定表示の再描画を要求した場合true。波動の描画保留とは独立。
     */
    static bool restoreAfterChartChange(const bool fromNeedsRedraw, DatabaseAlertDisplayController *fromAlerts,
            CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel, const bool fromKeptView = false) {
        // 波動も目印も動かなければ、既存の前後関係を保つ。時刻によるアラートの追加は確認する。
        if (!fromNeedsRedraw && fromKeptView) {
            if (fromAlerts == NULL) {
                return false;
            }

            fromAlerts.redraw(TimeCurrent());
            if (fromAlerts.hasCreatedMarkers()) {
                restorePanelOrder(fromStrength, NULL, fromPanel);
            }

            return true;
        }

        if (!fromNeedsRedraw && fromAlerts == NULL && fromPanel == NULL) {
            return false;
        }

        redrawFixedLayers(fromAlerts, fromStrength, fromPanel);

        return true;
    }

    /**
     * 分析後に前面を保てる場合は保存マーカーだけを照合する。
     * @return マーカーの復元を次の一括更新に予約するときだけtrue。
     */
    static bool restoreAfterAnalysis(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel, const bool fromBatchMarkers) {
        bool restore = DrawLayerOrder::take();
        if (!restore && fromPanel != NULL && fromPanel.canKeepFront() && !Util::isStrategyTester()) {
            DrawWorkload::recordPanelFrontSkip();
            if (fromObservations == NULL) {
                return false;
            }

            if (fromObservations.canKeepAfterAnalysis()) {
                DrawWorkload::recordMarkerRestoreSkip();

                return false;
            }

            if (!fromBatchMarkers) {
                restorePanelOrder(NULL, fromObservations, NULL);
            }

            return fromBatchMarkers;
        }

        if (fromBatchMarkers && fromObservations != NULL) {
            restorePanelOrder(fromStrength, NULL, fromPanel);

            return true;
        }

        restorePanelOrder(fromStrength, fromObservations, fromPanel);

        return false;
    }

    /**
     * DBアラートの上に通貨強弱、保存マーカー、波動パネルの順で表示する。
     * @param fromObservations 保存マーカーを更新済みの画面操作時はNULL。
     */
    static void restorePanelOrder(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel) {
        if (fromStrength != NULL) {
            fromStrength.redrawOnTop();
        }

        if (fromObservations != NULL) {
            ElliotUpdateDetailScope timing(detailMarkerRestore);
            fromObservations.redraw();
        }

        if (fromPanel != NULL) {
            fromPanel.requestBringToFront();
        }
    }

    /**
     * 画面操作後はDBアラートから描き直し、保存マーカーの二重描画を避ける。
     */
    static void redrawFixedLayers(DatabaseAlertDisplayController *fromAlerts,
            CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel) {
        if (fromAlerts != NULL) {
            fromAlerts.redraw(TimeCurrent());
        }

        restorePanelOrder(fromStrength, NULL, fromPanel);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH
