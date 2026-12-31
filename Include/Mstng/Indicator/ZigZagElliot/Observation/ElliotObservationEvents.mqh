//+------------------------------------------------------------------+
//|                                      ElliotObservationEvents.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_OBSERVATION_EVENTS_MQH
#define MSTNG_ELLIOT_OBSERVATION_EVENTS_MQH

#include <Mstng\Common\IndicatorMemoryTiming.mqh>
#include <Mstng\Draw\Observation\DrawH1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationAllControllerBase.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 全通貨観測のイベントを収集処理へ渡し、状態パネルを更新する。
 */
class ElliotObservationEvents {
private:
    /** 初期化済みの収集処理。 */
    ElliotObservationAllControllerBase *controller;

    /** 観測状態パネル。 */
    DrawH1ElliotObservationAllStatus *statusView;

    /** M5の取得品質表示・遅延補完を行う場合true。 */
    bool isM5;

    /** 巡回間隔（秒）。 */
    int timerSeconds;

    /** 最後にタイマーを受信した単調時刻（ミリ秒）。 */
    ulong lastObservationTimer;

    /** 遅延中の代替巡回時刻。通常タイマーで解除する。 */
    ulong lastObservationFallback;

    /** 状態表示失敗を出力済みの場合true。 */
    bool statusDrawErrorLogged;

public:
    /**
     * 初期化中に終了した場合も解放できるようにする。
     */
    ElliotObservationEvents() {
        this.controller = NULL;
        this.statusView = NULL;
    }

    /**
     * コントローラーの所有権を引き取り、初回表示を行う。失敗時もここで解放する。
     */
    bool start(
        ElliotObservationAllControllerBase *fromController,
        const int fromTimerSeconds,
        const bool fromVisible,
        const ENUM_BASE_CORNER fromCorner,
        const int fromX,
        const int fromY,
        const bool fromDetailVisible,
        const bool fromM5
    ) {
        this.controller = fromController;
        this.timerSeconds = fromTimerSeconds;
        this.isM5 = fromM5;
        this.statusDrawErrorLogged = false;
        this.statusView = new DrawH1ElliotObservationAllStatus(
            ChartID(), StringFormat("%I64d", ChartID()), fromCorner, fromX, fromY,
            fromDetailVisible, fromM5
        );
        if (this.statusView == NULL) {
            this.destroy();

            return false;
        }

        this.resetTimerGap();
        this.statusView.setVisible(fromVisible);
        this.updateStatusPanel();

        return true;
    }

    /**
     * 観測の終了時に表示と収集リソースを解放する。
     */
    void destroy() {
        if (this.statusView != NULL) {
            delete this.statusView;
            this.statusView = NULL;
        }

        if (this.controller != NULL) {
            delete this.controller;
            this.controller = NULL;
        }
    }

    /**
     * テスターの価格更新を通知し、LIVEではM5のタイマー遅延だけを補う。
     */
    int onCalculate(const int fromRatesTotal) {
        if (this.controller == NULL) {
            return fromRatesTotal;
        }

        int calculated = this.controller.onCalculate(fromRatesTotal);
        if (Util::isStrategyTester()) {
            this.updateStatusPanel();
        } else if (this.isM5 && this.shouldRunObservationFallback(GetTickCount64())) {
            this.controller.onTimer();
            this.updateStatusPanel();
        }

        return calculated;
    }

    /**
     * 通常の巡回とパネル表示をまとめて計測する。
     */
    void onTimer() {
        ulong eventStarted = GetMicrosecondCount();
        if (this.controller == NULL) {
            return;
        }

        this.resetTimerGap();
        this.controller.onTimer();
        this.updateStatusPanel();
        IndicatorMemoryTiming::recordTimer(eventStarted);
    }

private:
    /**
     * タイマー遅延の判定開始時刻を更新する。
     */
    void resetTimerGap() {
        if (this.isM5) {
            this.lastObservationTimer = GetTickCount64();
            this.lastObservationFallback = 0;
        }
    }

    /**
     * 収集状態と直近取得品質を状態パネルへ反映する。
     */
    void updateStatusPanel() {
        ulong displayStart = GetMicrosecondCount();
        H1ElliotObservationAllStatus *status = this.controller.getStatus();
        bool success = status == NULL || this.statusView.draw(status);
        if (this.isM5) {
            this.controller.finishM5Cycle(displayStart);
        }

        if (!success && !this.statusDrawErrorLogged) {
            string timeFrame = "H1";
            if (this.isM5) {
                timeFrame = "M5";
            }

            PrintFormat("[ERROR] %s Observation All status panel draw failed.", timeFrame);
            this.statusDrawErrorLogged = true;
        }
    }

    /**
     * タイマーが3周期届かない場合だけ、気配更新から最大1周期に1回巡回する。
     * 既存の基準足判定と保存待ち管理をそのまま使用する。
     */
    bool shouldRunObservationFallback(const ulong fromNow) {
        ulong interval = (ulong)this.timerSeconds * 1000;
        if (interval == 0 || fromNow - this.lastObservationTimer < interval * 3
                || (this.lastObservationFallback != 0 && fromNow - this.lastObservationFallback < interval)) {
            return false;
        }

        if (this.lastObservationFallback == 0) {
            PrintFormat("[INFO] M5_OBS_TIMER_GAP elapsedMs=%I64u fallback=OnCalculate",
                fromNow - this.lastObservationTimer);
        }

        this.lastObservationFallback = fromNow;

        return true;
    }
};

#endif // MSTNG_ELLIOT_OBSERVATION_EVENTS_MQH
