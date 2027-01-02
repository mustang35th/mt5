//+------------------------------------------------------------------+
//|                             ElliotAuxiliaryDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_AUXILIARY_DISPLAY_CONTROLLER_MQH
#define MSTNG_ZZE_ELLIOT_AUXILIARY_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Indicator\Ema200Indicator.mqh>
#include <Mstng\Indicator\GmmaIndicator.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotJapanTimeAxisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAuxiliaryTiming.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>

/**
 * GMMA・EMA200・日本時間軸の生成、イベント別の更新と解放を管理する。
 * ハンドルプールと計測結果の記録先は所有しない。
 */
class ElliotAuxiliaryDisplayController {
public:
    /**
     * 表示オブジェクトの生成前は解放対象を持たない。
     */
    ElliotAuxiliaryDisplayController() {
        this.gmmaIndicator = NULL;
        this.ema200Indicator = NULL;
    }

    /**
     * チャートの初期化時に共有ハンドルと右側の表示幅を各表示へ渡す。
     */
    bool initialize(MarketContext &fromMarketContext, OscillatorHandlePool *fromOscillatorHandlePool,
            const int fromInfoRightDistance) {
        return this.initializeGmma(fromMarketContext, fromOscillatorHandlePool)
            && this.initializeEma200(fromMarketContext, fromOscillatorHandlePool, fromInfoRightDistance)
            && this.timeAxis.initialize(fromMarketContext, fromInfoRightDistance);
    }

    /**
     * 履歴再計算では日本時間軸の更新を予約し、GMMA、EMA200の順に更新する。
     */
    void updateOnCalculate(ElliotAuxiliaryTiming *fromTiming, const bool fromTimerMode,
            const int fromPrevCalculated, const int fromRatesTotal, const datetime fromCurrentBarTime) {
        if (fromTimerMode && fromPrevCalculated == 0) {
            this.timeAxis.requestFullUpdate();
        }

        this.updateGmmaIndicator(fromTiming, fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);
        this.updateEma200Indicator(fromTiming, fromTimerMode, fromPrevCalculated == 0, fromCurrentBarTime);
    }

    /**
     * 日本時間軸と残り時間の更新を保留した場合もEMA200は更新する。
     */
    void updateOnTimer(ElliotAuxiliaryTiming *fromTiming, const bool fromTimerMode,
            const bool fromDeferAuxiliary = false) {
        if (!fromDeferAuxiliary) {
            this.timeAxis.update(fromTiming);
        }

        this.updateEma200Indicator(fromTiming, fromTimerMode);
    }

    /**
     * 日本時間軸の削除通知を次回の更新へ反映する。
     */
    void noticeAxisDeletion(const string fromName) {
        this.timeAxis.noticeAxisDeletion(fromName);
    }

    /**
     * 情報欄の幅に合わせて残り時間と取得済みEMAの文字を再配置する。
     */
    void repositionInfo(const int fromRightDistance) {
        int distance = DrawZigZagElliotInfoLayout::getXDistance(fromRightDistance);
        this.timeAxis.repositionRemainingTime(distance);
        if (this.ema200Indicator != NULL) {
            this.ema200Indicator.setReservedRightWidth(distance + 12);
            this.refreshEmaLabels();
        }
    }

    /**
     * 横方向の表示範囲が変わったときにEMA200ラベルを再配置する。
     */
    void refreshEmaLabels() {
        if (this.ema200Indicator != NULL) {
            this.ema200Indicator.refreshLabels();
        }
    }

    /**
     * 初期化途中の場合も、作成済みの表示だけを解放する。
     */
    void destroy() {
        if (this.gmmaIndicator != NULL) {
            this.gmmaIndicator.deinit();
            delete this.gmmaIndicator;
            this.gmmaIndicator = NULL;
        }

        if (this.ema200Indicator != NULL) {
            this.ema200Indicator.deinit();
            delete this.ema200Indicator;
            this.ema200Indicator = NULL;
        }

        this.timeAxis.destroy();
    }

private:
    /** GMMA表示。 */
    GmmaIndicator *gmmaIndicator;

    /** EMA200表示。 */
    Ema200Indicator *ema200Indicator;

    /** 日本時間軸の表示と定期更新。 */
    ElliotJapanTimeAxisController timeAxis;

    /**
     * 共有ハンドルを使用するGMMA表示を初期化する。
     */
    bool initializeGmma(MarketContext &fromMarketContext, OscillatorHandlePool *fromOscillatorHandlePool) {
        this.gmmaIndicator = new GmmaIndicator(fromMarketContext);

        if (this.gmmaIndicator == NULL) {
            return false;
        }

        this.gmmaIndicator.init(fromOscillatorHandlePool);

        return true;
    }

    /**
     * EMA200表示を初期化し、右側の情報欄と重ならない幅を確保する。
     */
    bool initializeEma200(MarketContext &fromMarketContext, OscillatorHandlePool *fromOscillatorHandlePool,
            const int fromInfoRightDistance) {
        this.ema200Indicator = new Ema200Indicator(fromMarketContext);

        if (this.ema200Indicator == NULL) {
            return false;
        }

        this.ema200Indicator.init(fromOscillatorHandlePool);
        this.ema200Indicator.setReservedRightWidth(
            DrawZigZagElliotInfoLayout::getXDistance(fromInfoRightDistance) + 12
        );

        return true;
    }

    /**
     * EMA200・GMMAの遅延を同じ経過時間で記録し、実際に更新した回だけ処理時間を集計する。
     * 準備中の表示は維持し、それ以外の失敗は再試行として扱う。
     */
    template<typename IndicatorType>
    void recordIndicatorUpdate(ElliotAuxiliaryTiming *fromTiming, IndicatorType *fromIndicator,
            const SlowOperationTimingStage fromStage,
            const ProcessingTimeMetric fromMetric, const ulong fromStarted, const bool fromSucceeded) {
        ulong elapsedMicroseconds = GetMicrosecondCount() - fromStarted;
        fromTiming.recordSlowOperation(fromStage, elapsedMicroseconds);
        if (!fromIndicator.wasUpdatePerformed()) {
            return;
        }

        string updateMode = fromIndicator.getLastUpdateMode();
        if (!fromSucceeded && updateMode != "準備中") {
            updateMode = "再試行";
        }

        fromTiming.recordProcessingTime(fromMetric, elapsedMicroseconds, fromSucceeded, updateMode);
    }

    /**
     * 計算イベントでGMMAを更新し、実際に処理した場合だけ結果を集計する。
     */
    void updateGmmaIndicator(ElliotAuxiliaryTiming *fromTiming, const int fromPrevCalculated,
            const int fromRatesTotal, const datetime fromCurrentBarTime) {
        if (this.gmmaIndicator != NULL) {
            ulong startMicroseconds = GetMicrosecondCount();
            bool isSucceeded = this.gmmaIndicator.update(
                fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);
            this.recordIndicatorUpdate(fromTiming, this.gmmaIndicator, stageGmma, processingGmma,
                startMicroseconds, isSucceeded);
        }
    }

    /**
     * EMA200表示を更新する。
     *
     * @param fromTiming チャートの計測結果の記録先
     * @param fromTimerMode タイマー実行の場合true
     * @param fromResetBuffers 履歴再計算に伴い全バッファを初期化する場合true
     * @param fromCurrentBarTime OnCalculateの最新足時刻。0の場合はEMA側で取得する
     */
    void updateEma200Indicator(ElliotAuxiliaryTiming *fromTiming, bool fromTimerMode,
            bool fromResetBuffers = false, const datetime fromCurrentBarTime = 0) {
        if (this.ema200Indicator != NULL) {
            ulong startMicroseconds = GetMicrosecondCount();
            bool isSucceeded = this.ema200Indicator.update(
                fromTimerMode, fromResetBuffers, fromCurrentBarTime);
            this.recordIndicatorUpdate(fromTiming, this.ema200Indicator, stageEma200, processingEma200,
                startMicroseconds, isSucceeded);
        }
    }
};

#endif // MSTNG_ZZE_ELLIOT_AUXILIARY_DISPLAY_CONTROLLER_MQH
