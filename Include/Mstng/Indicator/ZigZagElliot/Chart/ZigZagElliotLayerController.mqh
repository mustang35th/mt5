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
     * 波動・保存観測の状態欄の配置を維持した場合はアラートの追加時だけ前面順を復元する。
     * @param fromKeptView 保存観測の状態欄の配置を今回の画面変更で照合して維持した場合true。
     * @return 固定表示の再描画を要求した場合true。波動の描画保留とは独立。
     */
    static bool restoreAfterChartChange(const bool fromNeedsRedraw, DatabaseAlertDisplayController *fromAlerts,
            CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel, const bool fromKeptView = false) {
        // 波動も状態欄も動かなければ、既存の前後関係を保つ。時刻によるアラートの追加は確認する。
        if (!fromNeedsRedraw && fromKeptView) {
            if (fromAlerts == NULL) {
                return false;
            }

            fromAlerts.redraw(TimeCurrent());
            if (fromAlerts.hasCreatedMarkers()) {
                DrawWorkload::recordFront(frontAlert);
                restorePanelOrder(fromStrength, NULL, fromPanel);
            }

            return true;
        }

        if (!fromNeedsRedraw && fromAlerts == NULL && fromPanel == NULL) {
            return false;
        }

        DrawWorkload::recordFront(frontChart);
        redrawFixedLayers(fromAlerts, fromStrength, fromPanel);

        return true;
    }

    /**
     * 分析後に順位・保存観測の状態欄・波動パネルの復元要否を個別に判定する。
     * @return 状態欄の復元を次の一括更新に予約するときだけtrue。
     */
    static bool restoreAfterAnalysis(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel, const bool fromBatchStatus) {
        bool restore = DrawLayerOrder::take();
        bool tester = Util::isStrategyTester();
        bool keepStrength = !restore && !tester && fromPanel != NULL;
        if (keepStrength) {
            fromStrength = NULL;
        }

        if (keepStrength && keepPanelFront(fromPanel)) {
            fromPanel = NULL;
        } else if (!restore) {
            DrawWorkload::recordFront(frontPanel);
        }

        if (!tester && fromObservations != NULL && fromObservations.canKeepAfterAnalysis()) {
            DrawWorkload::recordStatusRestoreSkip();
            fromObservations = NULL;
        }

        bool deferStatus = fromBatchStatus && fromObservations != NULL;
        if (deferStatus) {
            fromObservations = NULL;
        }

        restorePanelOrder(fromStrength, fromObservations, fromPanel);

        return deferStatus;
    }

    /**
     * DBアラートの上に通貨強弱、保存観測の状態欄、波動パネルの順で表示する。
     * @param fromObservations 保存観測の状態欄を更新済みの画面操作時はNULL。
     */
    static void restorePanelOrder(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel) {
        if (fromStrength != NULL) {
            fromStrength.redrawOnTop();
        }

        if (fromObservations != NULL) {
            ElliotUpdateDetailScope timing(detailStatusRestore);
            fromObservations.redraw();
        }

        if (fromPanel != NULL) {
            fromPanel.requestBringToFront();
        }
    }

    /**
     * 画面操作後はDBアラートから描き直し、保存観測の状態欄の二重描画を避ける。
     */
    static void redrawFixedLayers(DatabaseAlertDisplayController *fromAlerts,
            CurrencyStrengthPairRankController *fromStrength, DrawElliotPanel *fromPanel) {
        if (fromAlerts != NULL) {
            fromAlerts.redraw(TimeCurrent());
        }

        // 新規の前面オブジェクトがなければ、サイズ変更と欠落だけを通常描画で確認する。
        // 復元前に消費し、復元中に発生した再試行要求は次回へ残す。
        if (fromPanel != NULL && !Util::isStrategyTester()) {
            bool restore = DrawLayerOrder::take() || (fromAlerts != NULL && fromAlerts.hasCreatedMarkers());
            if (!restore && keepPanelFront(fromPanel)) {
                fromPanel.draw();

                return;
            }
        }

        restorePanelOrder(fromStrength, NULL, fromPanel);
    }

private:
    /**
     * 前面を変更する描画がない場合に、正常な通常版パネルの前面維持を記録する。
     */
    static bool keepPanelFront(DrawElliotPanel *fromPanel) {
        if (!fromPanel.canKeepFront()) {
            return false;
        }

        DrawWorkload::recordPanelFrontSkip();

        return true;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH
