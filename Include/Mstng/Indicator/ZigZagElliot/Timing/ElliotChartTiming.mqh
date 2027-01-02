//+------------------------------------------------------------------+
//|                                            ElliotChartTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_CHART_TIMING_MQH
#define MSTNG_ZZE_ELLIOT_CHART_TIMING_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\SlowOperationTimingStats.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\Info\BidAskDrawTiming.mqh>
#include <Mstng\Draw\Info\DrawProcessingTime.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * チャートの処理時間表示、遅延診断および最大遅延時の描画内訳を管理する。
 */
class ElliotChartTiming {
public:
    /**
     * 初期化前は遅延診断を停止する。
     */
    ElliotChartTiming() {
        this.slowTimingEnabled = false;
        ArrayInitialize(this.pendingRows, false);
    }

    /**
     * テスターでは描画の遅延診断だけを停止する。
     */
    void setEnabled(const bool fromEnabled) {
        this.slowTimingEnabled = fromEnabled;
        this.initialDraw = true;
        DrawSyncTiming::reset(fromEnabled);
    }

    /**
     * 情報欄と同じ余白とフォントで処理時間表示を初期化する。
     */
    void initializeProcessingTimeDraw(int fromRightDistance) {
        DrawProperties displayProperties;
        this.processingTimeDraw.initialize(
            DrawZigZagElliotInfoLayout::getXDistance(fromRightDistance),
            displayProperties.elliotFontFace
        );
    }

    /**
     * 表示幅変更後も時計と処理時間の左端を揃える。
     */
    void repositionProcessingTime(const int fromRightDistance) {
        this.processingTimeDraw.reposition(DrawZigZagElliotInfoLayout::getXDistance(fromRightDistance));
    }

    /**
     * 処理時間ラベルの削除を通知する。
     */
    void noticeTimingDeletion(const string fromName) {
        this.processingTimeDraw.noticeDeletion(fromName);
    }

    /**
     * イベント内の処理時間ラベル更新をまとめる。
     */
    void beginProcessingTimeUpdateBatch() {
        this.processingTimeDraw.beginUpdateBatch();
    }

    /**
     * イベント内で保持した集計を反映し、前回の描画失敗も再試行する。
     */
    void endProcessingTimeUpdateBatch(const bool fromDeferLabels = false) {
        if (fromDeferLabels) {
            this.processingTimeDraw.endUpdateBatch(true);

            return;
        }

        ulong startMicroseconds = this.startSlowOperation();
        for (int i = 0; i < processingMetricCount; i++) {
            if (this.pendingRows[i]) {
                this.processingTimeDraw.updateRow((ProcessingTimeMetric)i, this.processingTimes[i]);
                this.pendingRows[i] = false;
            }
        }

        this.processingTimeDraw.endUpdateBatch();
        this.completeSlowOperation(stageLabels, startMicroseconds);
    }

    /**
     * 通常チャートの遅延計測を開始する。テスターでは時刻を取得しない。
     *
     * @return 計測開始マイクロ秒。無効時は0
     */
    ulong startSlowOperation() {
        if (!this.slowTimingEnabled) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * 遅延計測を終了し、しきい値以上の区間だけ保持する。
     *
     * @param fromStage 計測区間
     * @param fromStartMicroseconds 同じイベント内で取得した開始時刻
     */
    void completeSlowOperation(SlowOperationTimingStage fromStage, ulong fromStartMicroseconds) {
        if (!this.slowTimingEnabled) {
            return;
        }

        ulong elapsed = GetMicrosecondCount() - fromStartMicroseconds;
        this.slowOperationTimes.record(fromStage, elapsed);
        if (fromStage == stageElliotAnalysis) {
            DrawWorkload::recordOperation(workloadWaveAnalysis, elapsed);
        } else if (fromStage == stageStrengthUpdate) {
            DrawWorkload::recordOperation(workloadStrengthUpdate, elapsed);
        } else if (fromStage == stageM5ObservationUpdate) {
            DrawWorkload::recordOperation(workloadObservationUpdate, elapsed);
        }
    }

    /**
     * 既存計測を使い、失敗・待機を含む遅い区間を記録する。
     *
     * @param fromStage 計測区間
     * @param fromElapsedMicroseconds 区間の経過マイクロ秒
     */
    void recordSlowOperation(SlowOperationTimingStage fromStage, ulong fromElapsedMicroseconds) {
        if (!this.slowTimingEnabled) {
            return;
        }

        this.slowOperationTimes.record(fromStage, fromElapsedMicroseconds);
    }

    /**
     * 保持した遅延を最大60秒に1回出力する。出力自身の遅延は次回分に残す。
     * ログ生成・出力を計測し、完了時刻から次回の出力間隔を数える。
     */
    void flushSlowOperationDiagnostics(Logger &fromLogger, const string fromMethod) {
        if (!this.slowTimingEnabled) {
            return;
        }

        ulong currentTick = GetTickCount64();
        if (!this.slowOperationTimes.isLogDue(currentTick)) {
            return;
        }

        ulong startMicroseconds = GetMicrosecondCount();
        string message = this.slowOperationTimes.takeLog(currentTick);
        message += StringFormat(" chart=%I64d", ChartID());
        message += this.alertDisplayTiming.takeLog();
        message += this.waveDrawTiming.takeLog();
        message += this.bidAskTiming.takeLog();
        fromLogger.info(fromMethod, message);
        string syncLog = DrawSyncTiming::takeLog(GetMicrosecondCount());
        if (syncLog != "") {
            fromLogger.info(fromMethod, syncLog);
        }
        this.completeSlowOperation(stageLogOutput, startMicroseconds);
        this.slowOperationTimes.markLogCompleted(GetTickCount64());
    }

    /**
     * 全件を集計し、通常チャートの表示文字列は次の通常タイマーで行ごとに一度だけ生成する。
     *
     * @param fromIndex 更新処理・EMA200・GMMA・日本時間軸に対応する行番号
     * @param fromElapsedMicroseconds 今回の処理時間。単位はマイクロ秒
     * @param fromSucceeded 正常終了として集計する場合true
     * @param fromState 更新内容または再試行状態
     */
    void recordProcessingTime(const ProcessingTimeMetric fromIndex, ulong fromElapsedMicroseconds,
            bool fromSucceeded, string fromState) {
        if (fromIndex < 0 || fromIndex >= processingMetricCount) {
            return;
        }

        this.processingTimes[fromIndex].record(fromElapsedMicroseconds, fromSucceeded, fromState);
        if (this.slowTimingEnabled) {
            this.pendingRows[fromIndex] = true;

            return;
        }

        this.processingTimeDraw.updateRow(fromIndex, this.processingTimes[fromIndex]);
    }

    /**
     * 保存アラート表示の計測を開始する。テスターでは時計を読まない。
     */
    AlertDisplayTiming *beginAlertDisplayTiming() {
        if (!this.slowTimingEnabled) {
            return NULL;
        }

        this.alertDisplayTiming.begin();

        return GetPointer(this.alertDisplayTiming);
    }

    /**
     * 同一足の読込省略や失敗も含め、表示全体の最大時間と対応する内訳を記録する。
     */
    void completeAlertDisplayTiming(AlertDisplayTiming *fromTiming) {
        if (fromTiming == NULL) {
            return;
        }

        AlertDisplayTiming::mark(fromTiming, alertDisplayOther);
        if (this.slowOperationTimes.record(stageAlertDatabaseDisplay, fromTiming.total())) {
            fromTiming.keepPeak();
        }
    }

    /**
     * 通常チャートの気配単独更新だけを計測する。
     */
    BidAskDrawTiming *beginBidAskTiming() {
        if (!this.slowTimingEnabled) {
            return NULL;
        }

        this.bidAskTiming.begin();

        return GetPointer(this.bidAskTiming);
    }

    /**
     * 既存の遅延集計で最大値を更新した回の内訳を残す。
     */
    void completeBidAskTiming(BidAskDrawTiming *fromTiming) {
        if (fromTiming != NULL && this.slowOperationTimes.record(stageBidAsk, fromTiming.total())) {
            fromTiming.keepPeak();
        }
    }

    /**
     * 波動描画の計測を開始し、計測無効時にはNULLを返す。
     *
     * @param fromAnalysis 分析後の描画の場合true
     */
    WaveDrawTiming *beginWaveDrawTiming(const bool fromAnalysis) {
        if (!this.slowTimingEnabled) {
            return NULL;
        }

        WaveDrawTiming *timing = GetPointer(this.waveDrawTiming);
        timing.begin(fromAnalysis);

        return timing;
    }

    /**
     * 描画時間を記録し、最大時間を更新した回の内訳だけを保持する。
     */
    void completeWaveDrawTiming(WaveDrawTiming *fromTiming) {
        if (fromTiming == NULL) {
            return;
        }

        ulong elapsed = fromTiming.total();
        if (this.initialDraw) {
            DrawWorkload::recordOperation(workloadInitialDraw, elapsed);
            this.initialDraw = false;
        } else {
            DrawWorkload::recordOperation(workloadWaveDraw, elapsed);
            DrawChartActivity::recordWave(elapsed);
        }

        if (this.slowOperationTimes.record(stageWaveDraw, elapsed)) {
            fromTiming.keepPeak();
        }
    }

    /**
     * 未出力の遅延と最大所要時間の内訳を破棄する。
     */
    void resetDiagnostics() {
        this.slowTimingEnabled = false;
        this.slowOperationTimes.reset();
        DrawSyncTiming::reset(false);
        this.alertDisplayTiming.reset();
        this.waveDrawTiming.reset();
        this.bidAskTiming.reset();
    }

    /**
     * 処理時間ラベルと各行の統計を初期化する。
     */
    void clearProcessingTime() {
        this.processingTimeDraw.clear();

        for (int i = 0; i < processingMetricCount; i++) {
            this.processingTimes[i].reset();
            this.pendingRows[i] = false;
        }
    }

private:
    /** 通常チャートで遅延診断を記録する場合true。 */
    bool slowTimingEnabled;

    /** 初回描画を定常描画の区間合計から分ける。 */
    bool initialDraw;

    /** 未出力の遅延件数・最大経過時間。 */
    SlowOperationTimingStats slowOperationTimes;

    /** 保存アラート表示の今回分と最大値の内訳。 */
    AlertDisplayTiming alertDisplayTiming;

    /** 波動描画の今回分と、未出力の最大値に対応する内訳。 */
    WaveDrawTiming waveDrawTiming;

    /** 気配ラベル単独描画の今回分と最大値の内訳。 */
    BidAskDrawTiming bidAskTiming;

    /** 時計の下の処理時間表示。 */
    DrawProcessingTime processingTimeDraw;

    /** 更新処理・EMA200・GMMA・日本時間軸の独立した処理時間集計。 */
    ProcessingTimeStats processingTimes[processingMetricCount];

    /** 最新の集計をまだ表示文字列へ反映していない行。 */
    bool pendingRows[processingMetricCount];
};

#endif // MSTNG_ZZE_ELLIOT_CHART_TIMING_MQH
