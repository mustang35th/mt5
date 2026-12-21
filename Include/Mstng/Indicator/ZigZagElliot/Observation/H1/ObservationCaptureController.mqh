//+------------------------------------------------------------------+
//|                                 ObservationCaptureController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_CAPTURE_CONTROLLER_MQH
#define MSTNG_ZZE_OBSERVATION_CAPTURE_CONTROLLER_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationQueueItem.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationBarBoundary.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolProcessor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>

/**
 * 1通貨の事前分析と保存対象の取得を制御する。
 * 通常観測はFIFOへの登録成功時にだけ取得済みとする。
 */
class ObservationCaptureController {
public:
    /**
     * 収集開始時に設定値と非所有参照を受け取る。全参照先は収集コントローラーが所有する。
     */
    void configure(ObservationSymbolProcessor &fromProcessor, ObservationSymbolState &fromSymbols,
            ObservationBarBoundary &fromBoundary, ObservationSnapshotBuilder &fromBuilder,
            ObservationSnapshotWriter &fromWriter, ObservationDatabaseSession &fromDatabase,
            H1ElliotObservationAllStatus &fromStatus, const int fromQueueCapacity, const bool fromM5) {
        this.processor = GetPointer(fromProcessor);
        this.symbols = GetPointer(fromSymbols);
        this.boundary = GetPointer(fromBoundary);
        this.snapshotBuilder = GetPointer(fromBuilder);
        this.writer = GetPointer(fromWriter);
        this.database = GetPointer(fromDatabase);
        this.status = GetPointer(fromStatus);
        this.queueCapacity = fromQueueCapacity;
        this.isM5 = fromM5;
    }

    /**
     * 1通貨の分析待ちの基準足について分析し、固定SnapshotをFIFOへ追加する。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromDiscard 分析成功結果を保存せず破棄する場合true
     */
    void capturePendingObservation(
        const int fromIndex,
        const bool fromDiscard = false
    ) {
        if (!fromDiscard
                && this.writer.pendingCount() >= this.queueCapacity) {
            this.symbols.setSymbolStatus(
                fromIndex,
                "DB",
                "保存待ちキューが満杯"
            );

            return;
        }

        if (!fromDiscard && !this.database.prepareCaptureSource(fromIndex)) {
            return;
        }

        if (!this.processor.isAnalysisSeriesReady(fromIndex)) {
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "MN1-" + this.symbols.anchorTimeFrameText + "系列を準備中"
            );

            return;
        }

        datetime targetAnchorBarTime = this.symbols.pendingAnalysisAnchorBarTimes[fromIndex];
        bool boundaryChanged = false;
        datetime currentBarTime = 0;
        H1ElliotObservationQueueItem *queueItem = this.snapshotBuilder.build(
            fromIndex, fromDiscard, targetAnchorBarTime, this.database.databaseRun, this.status,
            boundaryChanged, currentBarTime
        );

        if (boundaryChanged) {
            if (fromDiscard) {
                this.boundary.handleTesterPreflightBoundaryChanged(fromIndex, currentBarTime);
            } else {
                this.boundary.handleBoundaryChangedDuringAnalysis(fromIndex, targetAnchorBarTime, currentBarTime);
            }

            return;
        }

        if (queueItem == NULL) {
            return;
        }

        if (!this.writer.enqueue(queueItem)) {
            delete queueItem;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "ERR",
                "Snapshotをキューへ追加できません"
            );

            return;
        }

        if (this.isM5) {
            this.status.symbolCaptureMetrics[fromIndex] = queueItem.snapshot.captureMetrics;
            this.status.symbolCaptureMetricsBarTimes[fromIndex] = targetAnchorBarTime;
        }

        this.symbols.markCaptured(fromIndex, targetAnchorBarTime);
    }

private:
    /** 価格系列の準備確認。 */
    ObservationSymbolProcessor *processor;

    /** 全銘柄の取得状態。 */
    ObservationSymbolState *symbols;

    /** 分析中の足切替処理。 */
    ObservationBarBoundary *boundary;

    /** 分析結果の固定処理。 */
    ObservationSnapshotBuilder *snapshotBuilder;

    /** 登録成功時にSnapshotの所有権を受け取る通常観測FIFO。 */
    ObservationSnapshotWriter *writer;

    /** 保存元とRunの確認先。 */
    ObservationDatabaseSession *database;

    /** 直近の取得品質を反映する表示状態。 */
    H1ElliotObservationAllStatus *status;

    /** 起動時に指定した保存待ち上限。 */
    int queueCapacity;

    /** 取得品質を記録するM5観測の場合true。 */
    bool isM5;
};

#endif // MSTNG_ZZE_OBSERVATION_CAPTURE_CONTROLLER_MQH
