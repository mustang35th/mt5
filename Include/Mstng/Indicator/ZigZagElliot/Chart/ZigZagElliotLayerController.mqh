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
 * 順位・保存マーカー・波動パネルの復元対象と実行タイミング。
 */
struct ElliotLayerRestorePlan {
    /** 通貨強弱の順位表示を復元する。 */
    bool restoreStrength;

    /** 保存マーカーを今すぐ復元する。 */
    bool restoreMarkers;

    /** 波動パネルを前面に戻す。 */
    bool restorePanel;

    /** 保存マーカーの復元を一括更新まで保留する。 */
    bool deferMarkers;
};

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
     * 分析後に順位・保存マーカー・波動パネルの復元要否を個別に判定する。
     * @return マーカーの復元を次の一括更新に予約するときだけtrue。
     */
    static bool restoreAfterAnalysis(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel, const bool fromBatchMarkers) {
        ElliotLayerRestorePlan plan = planAfterAnalysis(fromStrength, fromObservations, fromPanel, fromBatchMarkers);
        applyRestorePlan(plan, fromStrength, fromObservations, fromPanel);

        return plan.deferMarkers;
    }

    /**
     * DBアラートの上に通貨強弱、保存マーカー、波動パネルの順で表示する。
     * @param fromObservations 保存マーカーを更新済みの画面操作時はNULL。
     */
    static void restorePanelOrder(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel) {
        ElliotLayerRestorePlan plan;
        plan.restoreStrength = fromStrength != NULL;
        plan.restoreMarkers = fromObservations != NULL;
        plan.restorePanel = fromPanel != NULL;
        plan.deferMarkers = false;
        applyRestorePlan(plan, fromStrength, fromObservations, fromPanel);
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

private:
    /**
     * 前面の変更要求を一度だけ消費し、保存マーカーの保留と各表示の再利用を判定する。
     */
    static ElliotLayerRestorePlan planAfterAnalysis(CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel, const bool fromBatchMarkers) {
        ElliotLayerRestorePlan plan;
        plan.restoreStrength = fromStrength != NULL;
        plan.restorePanel = fromPanel != NULL;
        plan.restoreMarkers = fromObservations != NULL;

        bool restore = DrawLayerOrder::take();
        bool tester = Util::isStrategyTester();
        if (!restore && !tester && fromPanel != NULL) {
            // パネル単独の復旧では、その下の順位表示を作り直さない。
            plan.restoreStrength = false;
            if (fromPanel.canKeepFront()) {
                DrawWorkload::recordPanelFrontSkip();
                plan.restorePanel = false;
            } else {
                DrawWorkload::recordFront(frontPanel);
            }
        } else if (!restore) {
            DrawWorkload::recordFront(frontPanel);
        }

        // 前面復元時も選択・ホバー・座標・欠落を確認し、変化のない目印は維持する。
        if (!tester && fromObservations != NULL && fromObservations.canKeepAfterAnalysis()) {
            DrawWorkload::recordMarkerRestoreSkip();
            plan.restoreMarkers = false;
        }

        plan.deferMarkers = fromBatchMarkers && plan.restoreMarkers;
        if (plan.deferMarkers) {
            plan.restoreMarkers = false;
        }

        return plan;
    }

    /**
     * 順位、保存マーカー、波動パネルの順で対象の表示だけを復元する。
     */
    static void applyRestorePlan(const ElliotLayerRestorePlan &fromPlan,
            CurrencyStrengthPairRankController *fromStrength,
            M5ObservationDisplayController *fromObservations, DrawElliotPanel *fromPanel) {
        if (fromPlan.restoreStrength) {
            fromStrength.redrawOnTop();
        }

        if (fromPlan.restoreMarkers) {
            ElliotUpdateDetailScope timing(detailMarkerRestore);
            fromObservations.redraw();
        }

        if (fromPlan.restorePanel) {
            fromPanel.requestBringToFront();
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LAYER_CONTROLLER_MQH
