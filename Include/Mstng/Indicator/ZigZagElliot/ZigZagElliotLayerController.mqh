//+------------------------------------------------------------------+
//|                                  ZigZagElliotLayerController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH
#define MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH

#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayController.mqh>

/**
 * 波動描画後に重なる表示の順序を管理する。
 * 表示先は呼出時だけ参照し、描画の一括反映は呼出元で行う。
 */
class ZigZagElliotLayerController {
public:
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
