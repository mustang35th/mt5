//+------------------------------------------------------------------+
//|                                 ZigZagElliotPanelInteraction.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_PANEL_INTERACTION_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_PANEL_INTERACTION_MQH

#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayController.mqh>

/**
 * 通常版の共通パネル操作と保存マーカーのクリックを振り分ける。
 * 操作対象を保持せず、呼出元の描画バッチ内で状態同期と再描画要求を行う。
 */
class ZigZagElliotPanelInteraction {
public:
    /**
     * パネル、保存アラート、M5観測の順にクリックを処理する。
     *
     * @param fromObjectName クリックされたオブジェクト名。
     * @param fromPanel 共有パネル。未初期化の場合はNULL。
     * @param fromDatabaseAlerts 保存アラート表示。無効の場合はNULL。
     * @param fromObservations M5観測表示。無効の場合はNULL。
     * @param fromChart パネル表示状態の同期先。未初期化の場合はNULL。
     * @return 操作を処理した場合true。falseの場合は通常のチャート操作へ進む。
     */
    static bool onObjectClick(const string fromObjectName, DrawElliotPanel *fromPanel,
            DatabaseAlertDisplayController *fromDatabaseAlerts,
            M5ObservationDisplayController *fromObservations, ElliotChartController *fromChart) {
        if (fromPanel != NULL) {
            ENUM_ELLIOT_PANEL_ACTION action = fromPanel.onObjectClick(fromObjectName);
            if (action != ELLIOT_PANEL_ACTION_NONE) {
                completePanelAction(action, fromPanel, fromDatabaseAlerts, fromObservations, fromChart);

                return true;
            }
        }

        if (fromDatabaseAlerts != NULL && fromDatabaseAlerts.onObjectClick(fromObjectName)) {
            syncAndRedraw(fromChart, NULL);

            return true;
        }

        if (fromObservations != NULL && fromObservations.onObjectClick(fromObjectName)) {
            fromObservations.redraw();
            syncAndRedraw(fromChart, NULL);

            return true;
        }

        return false;
    }

    /**
     * 現在表示へ戻す。手動操作と同じ状態切替と表示同期を使う。
     */
    static void returnToLive(DrawElliotPanel *fromPanel, M5ObservationDisplayController *fromObservations,
            ElliotChartController *fromChart) {
        if (fromPanel == NULL || !fromPanel.canReturnToLive()) {
            return;
        }

        fromPanel.showLive();
        completePanelAction(ELLIOT_PANEL_ACTION_HANDLED, fromPanel, NULL, fromObservations, fromChart);
    }

private:
    /**
     * パネル操作後に移動先の履歴、マーカー選択とチャート表示を同期する。
     */
    static void completePanelAction(const ENUM_ELLIOT_PANEL_ACTION fromAction, DrawElliotPanel *fromPanel,
            DatabaseAlertDisplayController *fromDatabaseAlerts, M5ObservationDisplayController *fromObservations,
            ElliotChartController *fromChart) {
        if (fromDatabaseAlerts != NULL && fromPanel.getSavedAlertId() > 0) {
            if (fromAction == ELLIOT_PANEL_ACTION_PREVIOUS) {
                fromDatabaseAlerts.navigatePanel(-1);
            } else if (fromAction == ELLIOT_PANEL_ACTION_NEXT) {
                fromDatabaseAlerts.navigatePanel(1);
            }
        } else if (fromObservations != NULL) {
            if (fromAction == ELLIOT_PANEL_ACTION_PREVIOUS) {
                fromObservations.navigatePanel(-1);
            } else if (fromAction == ELLIOT_PANEL_ACTION_NEXT) {
                fromObservations.navigatePanel(1);
            } else {
                fromObservations.redraw();
            }
        }

        syncAndRedraw(fromChart, fromPanel);
    }

    /**
     * 表示状態を同期し、操作後の再描画を要求する。
     * @param fromPanelToDraw パネル側で描画が必要な場合の対象。マーカー選択時は描画済みのためNULL。
     */
    static void syncAndRedraw(ElliotChartController *fromChart, DrawElliotPanel *fromPanelToDraw) {
        if (fromChart != NULL) {
            fromChart.syncElliotPanelState();
        }

        if (fromPanelToDraw != NULL) {
            fromPanelToDraw.draw();
        }

        DrawChartRedrawBatch::request(0);
    }
};

#endif
