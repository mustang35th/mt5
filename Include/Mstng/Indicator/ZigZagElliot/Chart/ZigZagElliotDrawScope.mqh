//+------------------------------------------------------------------+
//|                                        ZigZagElliotDrawScope.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_DRAW_SCOPE_MQH
#define MSTNG_ZIGZAG_ELLIOT_DRAW_SCOPE_MQH

#include <Mstng\Common\SlowOperationTimingStats.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>

/**
 * 一つのイベントで発生したパネル更新とチャート再描画を、終了時に順番に反映する。
 */
class ZigZagElliotDrawBatch {
public:
    /**
     * パネルの描画要求を保留する。チャート再描画はメンバーのスコープで保留する。
     *
     * @param fromPanel 共有パネル。未初期化の場合はNULL。
     */
    ZigZagElliotDrawBatch(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
        if (this.panel != NULL) {
            this.panel.beginDrawBatch();
        }
    }

    /**
     * 早期returnでもパネルを先に描画し、最後にチャートへ一度だけ反映する。
     */
    ~ZigZagElliotDrawBatch() {
        this.finish();
    }

    /**
     * 計測終了前に保留中の描画を反映する。複数回呼ばれても再描画しない。
     * @param fromTiming タイマーの明示終了時のみ区間を記録する。
     */
    void finish(ZigZagElliotEventTiming *fromTiming = NULL) {
        this.finishPanel(fromTiming != NULL);
        if (fromTiming != NULL) {
            fromTiming.markTimer(timerPanel);
        }

        this.finishViewCache();
        if (fromTiming != NULL) {
            fromTiming.markTimer(timerViewCache);
        }

        bool redrawn = this.finishRedraw();
        if (redrawn && fromTiming != NULL) {
            fromTiming.markTimer(timerChartRedraw);
        }
    }

    /**
     * 表示情報の共有を解除する前にパネルを反映する。タイマーでは保留中の削除通知も照合する。
     */
    void finishPanel(const bool fromTimer = false) {
        if (this.panel != NULL) {
            this.panel.endDrawBatch(fromTimer);
            this.panel = NULL;
        }
    }

    /**
     * イベント内で共有した表示情報を解放する。
     */
    void finishViewCache() {
        this.viewCache.finish();
    }

    /**
     * 外側のチャート再描画要求を反映したか返す。
     */
    bool finishRedraw() {
        return this.redrawBatch.finishAndReport();
    }

private:
    /** イベント中だけ参照する共有パネル。 */
    DrawElliotPanel *panel;

    /** パネルの反映まで同じチャートの表示情報を共有する。 */
    DrawChartViewCache viewCache;

    /** パネルの反映が済むまでチャート再描画を保留する。 */
    DrawChartRedrawBatch redrawBatch;
};

/**
 * 計測ラベルの更新をイベント内でまとめ、早期終了時にも一度だけ反映する。
 */
class ZigZagElliotProcessingBatch {
public:
    /**
     * チャートの準備完了後に計測ラベルの更新を保留する。
     */
    ZigZagElliotProcessingBatch(ElliotChartController *fromChart) {
        this.chart = fromChart;
        if (this.chart != NULL) {
            this.chart.beginProcessingTimeUpdateBatch();
        }
    }

    /**
     * 履歴待ちなどで未反映のまま終了した場合も保留を解除する。
     */
    ~ZigZagElliotProcessingBatch() {
        this.finish();
    }

    /**
     * 計測区間を閉じる前に明示的に反映できるようにする。
     */
    void finish(const bool fromDeferLabels = false) {
        if (this.chart != NULL) {
            this.chart.endProcessingTimeUpdateBatch(fromDeferLabels);
            this.chart = NULL;
        }
    }

private:
    /** イベントの間だけ借用するチャート制御。 */
    ElliotChartController *chart;
};

/**
 * 通貨強弱の再描画をスコープ内で保留し、早期終了時にも必ず一度だけ解除する。
 */
class ZigZagElliotStrengthBatch {
public:
    /**
     * 同じ区間の開始と終了に使う通貨強弱と計測先を借用する。
     */
    ZigZagElliotStrengthBatch(CurrencyStrengthPairRankController *fromStrength, ElliotChartController *fromChart) {
        this.currencyStrengthController = fromStrength;
        this.chartController = fromChart;
        this.active = true;
        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.beginRedrawBatch();
        }
    }

    /**
     * 明示的な解除を経由しない場合も保留を解除する。
     */
    ~ZigZagElliotStrengthBatch() {
        this.finish();
    }

    /**
     * ログや計測の前に保留を解除する。解除済みの場合は何もしない。
     * @param fromForceRedraw 通貨強弱以外の変更でも再描画する場合true。
     */
    void finish(const bool fromForceRedraw = false) {
        if (!this.active) {
            return;
        }

        this.active = false;
        ulong startMicroseconds = 0;
        if (this.chartController != NULL) {
            startMicroseconds = this.chartController.startSlowOperation();
        }

        if (this.currencyStrengthController != NULL) {
            this.currencyStrengthController.endRedrawBatch(fromForceRedraw);
        } else if (fromForceRedraw) {
            DrawChartRedrawBatch::request(0);
        }

        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(stageRedraw, startMicroseconds);
        }
    }

private:
    /** 通貨強弱の再描画制御。未初期化の場合はNULL。 */
    CurrencyStrengthPairRankController *currencyStrengthController;

    /** 再描画の計測先。 */
    ElliotChartController *chartController;

    /** 保留の解除と計測がまだ完了していない場合true。 */
    bool active;
};

#endif // MSTNG_ZIGZAG_ELLIOT_DRAW_SCOPE_MQH
