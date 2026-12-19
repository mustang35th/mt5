//+------------------------------------------------------------------+
//|                                   ObservationSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_SNAPSHOT_BUILDER_MQH
#define MSTNG_ZZE_OBSERVATION_SNAPSHOT_BUILDER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ZigZagElliotObservationSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCapture.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationQueueItem.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>

/**
 * H1・M5観測用の分析領域を通貨別に管理し、事前分析または同一足のSnapshotを生成する。
 */
class ObservationSnapshotBuilder {
public:
    /**
     * 分析領域の所有権を未取得にする。
     */
    ObservationSnapshotBuilder() {
        for (int i = 0; i < ArraySize(this.availableAnalyses); i++) {
            this.availableAnalyses[i] = NULL;
        }
    }

    /**
     * Controllerの生存中に限り、固定Profileと分析に必要な非所有参照を使用する。
     */
    void configure(
        ZigZagElliotObservationProfile &fromProfile,
        ObservationSymbolState &fromSymbols,
        M5ObservationCycleTiming &fromTiming,
        OscillatorHandleManager *fromManager,
        M5ObservationCorrectionCapture &fromCorrection,
        Logger &fromLogger,
        const int fromTimerSeconds
    ) {
        this.observationProfile = GetPointer(fromProfile);
        this.symbols = GetPointer(fromSymbols);
        this.cycleTiming = GetPointer(fromTiming);
        this.oscillatorHandleManager = fromManager;
        this.correctionCapture = GetPointer(fromCorrection);
        this.logger = GetPointer(fromLogger);
        this.timerSeconds = fromTimerSeconds;
    }

    /**
     * ハンドル解放前に各通貨の分析領域と非所有参照をクリアする。
     */
    void clear() {
        for (int i = 0; i < ArraySize(this.availableAnalyses); i++) {
            if (this.availableAnalyses[i] != NULL) {
                delete this.availableAnalyses[i];
                this.availableAnalyses[i] = NULL;
            }
        }

        this.observationProfile = NULL;
        this.symbols = NULL;
        this.cycleTiming = NULL;
        this.oscillatorHandleManager = NULL;
        this.correctionCapture = NULL;
        this.logger = NULL;
    }

    /**
     * 同じ基準足の分析だけを採用し、事前分析の場合は結果を保存しない。
     *
     * @param boundaryChanged 基準足の変化時にtrue。時刻が0の場合も変化として扱う。
     * @param currentBarTime 境界変化時の新しい基準足。
     * @return 保存用の固定済み観測。事前分析、再試行、境界変化時はNULL。
     */
    H1ElliotObservationQueueItem *build(
        const int fromIndex,
        const bool fromDiscard,
        const datetime targetH1BarTime,
        const ZigZagElliotAlertRunEntity &fromRun,
        H1ElliotObservationAllStatus &fromStatus,
        bool &boundaryChanged,
        datetime &currentBarTime
    ) {
        boundaryChanged = false;
        currentBarTime = 0;
        string symbolName = this.symbols.symbolNames[fromIndex];
        datetime beforeH1BarTime = iTime(
            symbolName,
            this.observationProfile.getAnchorTimeFrame(),
            0
        );

        if (beforeH1BarTime != targetH1BarTime) {
            boundaryChanged = true;
            currentBarTime = beforeH1BarTime;

            return NULL;
        }

        if (fromDiscard) {
            this.symbols.setSymbolStatus(
                fromIndex,
                "RUN",
                "TESTER事前分析中"
            );
        } else {
            this.symbols.setSymbolStatus(fromIndex, "RUN", "Elliott分析中");
        }

        ElliotAll *elliotAll = this.prepareAnalysis(fromIndex, symbolName);
        if (elliotAll == NULL) {
            return NULL;
        }

        MqlTick quoteTick;
        ulong analysisElapsed = 0;
        if (!this.analyze(fromIndex, fromDiscard, symbolName, targetH1BarTime, elliotAll,
                quoteTick, analysisElapsed, boundaryChanged, currentBarTime)) {
            return NULL;
        }

        if (fromDiscard) {
            delete elliotAll;
            this.symbols.analysisReadyFlags[fromIndex] = true;
            this.symbols.testerPreflightH1BarTimes[fromIndex] =
                targetH1BarTime;
            this.symbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
            this.symbols.symbolRetryCounts[fromIndex] = 0;
            this.symbols.setSymbolStatus(
                fromIndex,
                "WAIT",
                "TESTER事前分析成功"
            );

            return NULL;
        }

        return this.freezeSnapshot(fromIndex, symbolName, targetH1BarTime, elliotAll, quoteTick,
            analysisElapsed, fromRun, fromStatus, boundaryChanged, currentBarTime);
    }

private:
    /** 通常観測の固定後に初期化したM5分析領域。銘柄ごとに最大1件。 */
    ElliotAll *availableAnalyses[28];

    /** 起動時に固定した観測Profile。 */
    ZigZagElliotObservationProfile *observationProfile;

    /** 通貨ごとの分析試行と進捗。 */
    ObservationSymbolState *symbols;

    /** M5の巡回時間計測。 */
    M5ObservationCycleTiming *cycleTiming;

    /** 基準足ごとの分析ハンドル。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /** 通常観測の固定後に使用する補正収集処理。 */
    M5ObservationCorrectionCapture *correctionCapture;

    /** Controllerと共有するロガー。 */
    Logger *logger;

    /** 分析へ渡すタイマー秒数。 */
    int timerSeconds;

    /**
     * 所有権を呼出側へ移し、失敗時は従来どおり呼出側で破棄する。
     * 異なる市場・時間足・価格桁数で作成した領域は使い回さない。
     */
    ElliotAll *acquireAnalysis(const int fromIndex, MarketContext &fromContext) {
        ElliotAll *analysis = this.availableAnalyses[fromIndex];
        this.availableAnalyses[fromIndex] = NULL;
        if (analysis != NULL) {
            if (analysis.marketContext.symbolName == fromContext.symbolName
                    && analysis.marketContext.timeFrame == fromContext.timeFrame
                    && analysis.marketContext.timeFrameLabel == fromContext.timeFrameLabel
                    && analysis.marketContext.digits == fromContext.digits) {
                return analysis;
            }

            delete analysis;
        }

        return new ElliotAll(fromContext);
    }

    /**
     * 通常観測と補正情報の固定後に結果・ハンドル参照を消去し、次回のM5分析に備える。
     */
    void recycleAnalysis(const int fromIndex, ElliotAll *fromAnalysis) {
        if (!this.observationProfile.isM5()) {
            delete fromAnalysis;
            return;
        }

        fromAnalysis.resetForAnalysis();
        this.availableAnalyses[fromIndex] = fromAnalysis;
    }

    /**
     * 通貨専用の分析領域に使用するハンドルと時間足を設定する。
     */
    ElliotAll *prepareAnalysis(const int fromIndex, const string symbolName) {
        MarketContext marketContext(
            symbolName,
            this.observationProfile.getAnchorTimeFrame()
        );
        OscillatorHandlePool *handlePool =
            this.oscillatorHandleManager.getPoolByIndex(fromIndex);

        if (handlePool == NULL) {
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "ERR",
                "オシレーターハンドルがありません"
            );

            return NULL;
        }

        ElliotAll *elliotAll = this.acquireAnalysis(fromIndex, marketContext);

        if (elliotAll == NULL) {
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "ERR",
                "分析オブジェクトを生成できません"
            );

            return NULL;
        }

        elliotAll.isTimer = true;
        elliotAll.timerSeconds = this.timerSeconds;
        elliotAll.setAnalysisStartTimeFrame(
            this.observationProfile.getAnalysisStartTimeFrame()
        );
        elliotAll.setOscillatorHandlePool(handlePool);

        return elliotAll;
    }

    /**
     * 分析を実行し、気配取得後と分析後に基準足を再確認する。失敗時は分析領域を解放する。
     */
    bool analyze(
        const int fromIndex,
        const bool fromDiscard,
        const string symbolName,
        const datetime targetH1BarTime,
        ElliotAll *elliotAll,
        MqlTick &quoteTick,
        ulong &analysisElapsed,
        bool &boundaryChanged,
        datetime &currentBarTime
    ) {
        ZeroMemory(quoteTick);

        if (this.observationProfile.isM5()) {
            if (!SymbolInfoTick(symbolName, quoteTick)
                    || !MathIsValidNumber(quoteTick.bid)
                    || !MathIsValidNumber(quoteTick.ask)
                    || quoteTick.bid <= 0.0 || quoteTick.ask < quoteTick.bid) {
                delete elliotAll;
                this.symbols.symbolRetryCounts[fromIndex]++;
                this.symbols.setSymbolStatus(fromIndex, "RETRY", "有効な同一気配を取得待ち");

                return false;
            }

            // 気配取得で基準系列が更新された場合も、前バーへ付け替えない。
            datetime quoteBarTime = iTime(symbolName, PERIOD_M5, 0);
            long quoteServerTime = quoteTick.time;
            if (quoteTick.time_msc > 0) {
                quoteServerTime = quoteTick.time_msc / 1000;
            }
            if (quoteBarTime != targetH1BarTime
                    || quoteServerTime >= targetH1BarTime + PeriodSeconds(PERIOD_M5)) {
                delete elliotAll;
                boundaryChanged = true;
                currentBarTime = quoteBarTime;

                return false;
            }
        }

        ulong analysisStartedTick = GetTickCount64();
        if (this.observationProfile.isM5()) {
            if (!fromDiscard) {
                this.symbols.captureAnalysisAttempts[fromIndex]++;
            }
            ulong analysisStart = GetMicrosecondCount();
            elliotAll.analyze(quoteTick);
            this.cycleTiming.analysisUs += GetMicrosecondCount() - analysisStart;
            this.cycleTiming.analyses++;
        } else {
            elliotAll.analyze();
        }
        analysisElapsed = GetTickCount64() - analysisStartedTick;

        datetime afterH1BarTime = iTime(
            symbolName,
            this.observationProfile.getAnchorTimeFrame(),
            0
        );

        if (afterH1BarTime != targetH1BarTime) {
            delete elliotAll;

            boundaryChanged = true;
            currentBarTime = afterH1BarTime;

            return false;
        }

        if (!elliotAll.isAnalysisSucceeded
                || elliotAll.elliotCurrent == NULL) {
            delete elliotAll;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "Elliott分析を再試行"
            );

            return false;
        }

        return true;
    }

    /**
     * 同一気配で観測値・取得品質を固定し、元観測の確定後に補正を取得する。
     * 終了時に分析領域を解放または再利用する。
     */
    H1ElliotObservationQueueItem *freezeSnapshot(
        const int fromIndex,
        const string symbolName,
        const datetime targetH1BarTime,
        ElliotAll *elliotAll,
        const MqlTick &quoteTick,
        const ulong analysisElapsed,
        const ZigZagElliotAlertRunEntity &fromRun,
        H1ElliotObservationAllStatus &fromStatus,
        bool &boundaryChanged,
        datetime &currentBarTime
    ) {
        H1ElliotObservationQueueItem *queueItem =
            new H1ElliotObservationQueueItem();

        if (queueItem == NULL) {
            delete elliotAll;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "ERR",
                "Snapshot領域を確保できません"
            );

            return NULL;
        }

        ZigZagElliotAlertRunEntity snapshotRun = fromRun;

        if (snapshotRun.id <= 0) {
            snapshotRun.id = 1;
        }

        bool isBuilt = false;
        if (this.observationProfile.isM5()) {
            ZigZagElliotObservationCaptureMetricsEntity captureMetrics;
            ZeroMemory(captureMetrics);
            captureMetrics.hasAnalysisElapsedMs = true;
            captureMetrics.analysisElapsedMs = (long)analysisElapsed;
            captureMetrics.hasAnalysisAttemptCount = true;
            captureMetrics.analysisAttemptCount = this.symbols.captureAnalysisAttempts[fromIndex];

            ulong snapshotStart = GetMicrosecondCount();
            isBuilt = ZigZagElliotObservationSnapshotBuilder::build(
                elliotAll,
                snapshotRun,
                targetH1BarTime,
                queueItem.snapshot,
                this.observationProfile,
                quoteTick,
                captureMetrics
            );
            this.cycleTiming.snapshotUs += GetMicrosecondCount() - snapshotStart;
        } else {
            isBuilt = ZigZagElliotObservationSnapshotBuilder::build(
                elliotAll,
                snapshotRun,
                targetH1BarTime,
                queueItem.snapshot
            );
        }

        if (!isBuilt) {
            delete elliotAll;
            delete queueItem;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "Snapshot生成を再試行"
            );

            return NULL;
        }

        if (this.observationProfile.isM5()) {
            // Builder完了までを計測し、FIFO・DB待ち時間は含めない。
            datetime finalBarTime = iTime(symbolName, PERIOD_M5, 0);
            if (finalBarTime != targetH1BarTime) {
                delete elliotAll;
                delete queueItem;
                boundaryChanged = true;
                currentBarTime = finalBarTime;

                return NULL;
            }

            long captureMarketTime = (long)TimeCurrent();
            ulong captureFinishedTick = GetTickCount64();
            queueItem.snapshot.captureMetrics.hasCaptureMarketTime =
                captureMarketTime > 0;
            queueItem.snapshot.captureMetrics.captureMarketTime = captureMarketTime;
            queueItem.snapshot.captureMetrics.hasCaptureElapsedMs =
                this.symbols.captureTargetBarTimes[fromIndex] == targetH1BarTime;
            queueItem.snapshot.captureMetrics.captureElapsedMs =
                (long)(captureFinishedTick - this.symbols.captureDetectedTicks[fromIndex]);
        }

        // 通常観測と取得品質を先に固定し、補正の遅延で通常観測を捨てない。
        if (this.correctionCapture.isEnabled()) {
            ulong correctionStart = GetMicrosecondCount();
            queueItem.correction = this.correctionCapture.capture(elliotAll, (long)analysisElapsed);
            this.cycleTiming.correctionUs += GetMicrosecondCount() - correctionStart;
            if (queueItem.correction == NULL) {
                fromStatus.correction.captureFailures++;
                this.logger.error(__FUNCTION__, "Correction snapshot allocation failed; original observation is retained");
            }
        }

        this.recycleAnalysis(fromIndex, elliotAll);
        queueItem.symbolName = symbolName;
        queueItem.anchorBarTime = targetH1BarTime;

        return queueItem;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_SNAPSHOT_BUILDER_MQH
