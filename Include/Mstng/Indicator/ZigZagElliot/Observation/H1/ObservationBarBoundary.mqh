//+------------------------------------------------------------------+
//|                                       ObservationBarBoundary.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_BAR_BOUNDARY_MQH
#define MSTNG_ZZE_OBSERVATION_BAR_BOUNDARY_MQH

#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * H1・M5観測の足切替、初検出時刻と分析中の欠損を管理する。
 */
class ObservationBarBoundary {
public:
    /**
     * 収集元の設定と通貨状態を参照する。参照先の所有権は移さない。
     */
    void configure(
        ZigZagElliotObservationProfile &fromProfile,
        ObservationSymbolState &fromSymbols,
        Logger &fromLogger,
        const bool fromTesterWithoutSaveWindow
    ) {
        this.observationProfile = GetPointer(fromProfile);
        this.symbols = GetPointer(fromSymbols);
        this.logger = GetPointer(fromLogger);
        this.testerWithoutSaveWindow = fromTesterWithoutSaveWindow;
    }

    /**
     * 観測期間の欠損件数をリセットする。
     */
    void reset() {
        this.totalGapCount = 0;
    }

    /**
     * 全通貨の累積欠損件数を返す。
     */
    int getGapCount() {
        return this.totalGapCount;
    }

    /**
     * M5用の初検出計測を更新する。バーが同じなら待機時間と試行回数を保持する。
     *
     * @param fromIndex 対象通貨インデックス。
     * @param fromBarTime 検出した観測基準バー。
     */
    void observeCaptureBoundary(const int fromIndex, const datetime fromBarTime) {
        if (!this.observationProfile.isM5() || fromBarTime <= 0
                || this.symbols.captureTargetBarTimes[fromIndex] == fromBarTime) {
            return;
        }

        this.symbols.captureTargetBarTimes[fromIndex] = fromBarTime;
        this.symbols.captureDetectedTicks[fromIndex] = GetTickCount64();
        this.symbols.captureAnalysisAttempts[fromIndex] = 0;
    }

    /**
     * 新しいH1境界を通貨状態へ反映する。
     *
     * 前の分析待ちが残っている場合は復元不能な欠損として記録し、現在足を
     * 新しい分析対象にする。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromCurrentH1BarTime 新しいH1バー開始時刻
     * @param fromCountGaps 前区間を通常の欠損として集計する場合true
     */
    void handleNewBoundary(
        const int fromIndex,
        const datetime fromCurrentH1BarTime,
        const bool fromCountGaps
    ) {
        datetime previousBarTime =
            this.symbols.lastDetectedH1BarTimes[fromIndex];
        datetime pendingBarTime =
            this.symbols.pendingAnalysisH1BarTimes[fromIndex];
        int skippedBarCount = this.countSkippedH1Bars(
            this.symbols.symbolNames[fromIndex],
            previousBarTime,
            fromCurrentH1BarTime
        );

        if (fromCountGaps && skippedBarCount > 0) {
            this.totalGapCount += skippedBarCount;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Skipped %s observations detected. symbol=%s previous=%s current=%s gaps=%d",
                    ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5()),
                    this.symbols.symbolNames[fromIndex],
                    ObservationLogFormat::formatDateTime(previousBarTime),
                    ObservationLogFormat::formatDateTime(fromCurrentH1BarTime),
                    skippedBarCount
                )
            );
        }

        if (fromCountGaps && pendingBarTime > 0 && pendingBarTime < fromCurrentH1BarTime) {
            this.totalGapCount++;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "%s observation gap detected. symbol=%s pending=%s current=%s",
                    ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5()),
                    this.symbols.symbolNames[fromIndex],
                    ObservationLogFormat::formatDateTime(pendingBarTime),
                    ObservationLogFormat::formatDateTime(fromCurrentH1BarTime)
                )
            );
            this.symbols.setSymbolStatus(
                fromIndex,
                "GAP",
                "前H1の分析が完了せず欠損"
            );
        }

        this.observeCaptureBoundary(fromIndex, fromCurrentH1BarTime);
        this.symbols.lastDetectedH1BarTimes[fromIndex] = fromCurrentH1BarTime;
        this.symbols.pendingAnalysisH1BarTimes[fromIndex] = fromCurrentH1BarTime;
        this.symbols.symbolRetryCounts[fromIndex] = 0;
    }

    /**
     * TESTER事前分析中のH1境界変化を欠損にせず現在足へ追従する。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromCurrentH1BarTime 現在H1バー開始時刻
     */
    void handleTesterPreflightBoundaryChanged(
        const int fromIndex,
        const datetime fromCurrentH1BarTime
    ) {
        this.observeCaptureBoundary(fromIndex, fromCurrentH1BarTime);
        this.symbols.analysisReadyFlags[fromIndex] = false;
        this.symbols.lastDetectedH1BarTimes[fromIndex] =
            fromCurrentH1BarTime;
        this.symbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
        this.symbols.currentH1BarTimes[fromIndex] =
            fromCurrentH1BarTime;
        this.symbols.symbolRetryCounts[fromIndex]++;

        if (fromCurrentH1BarTime > 0) {
            this.symbols.pendingAnalysisH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
        }

        if (fromCurrentH1BarTime > this.symbols.currentBatchH1BarTime) {
            this.symbols.currentBatchH1BarTime = fromCurrentH1BarTime;
        }
        this.symbols.setSymbolStatus(
            fromIndex,
            "WAIT",
            "H1境界更新後にTESTER事前分析を再試行"
        );
    }

    /**
     * 分析前後にH1境界が変化した場合、旧対象を欠損として現在足へ進める。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromTargetH1BarTime 旧分析対象H1バー開始時刻
     * @param fromCurrentH1BarTime 現在のH1バー開始時刻
     */
    void handleBoundaryChangedDuringAnalysis(
        const int fromIndex,
        const datetime fromTargetH1BarTime,
        const datetime fromCurrentH1BarTime
    ) {
        if (this.observationProfile.isM5() && this.testerWithoutSaveWindow
                && this.symbols.lastCapturedH1BarTimes[fromIndex] <= 0
                && fromCurrentH1BarTime > fromTargetH1BarTime) {
            this.handleTesterPreflightBoundaryChanged(fromIndex, fromCurrentH1BarTime);
            // 移行先ではまだ解析していないので、次イベントの初回試行を許可する。
            this.symbols.lastDetectedH1BarTimes[fromIndex] = fromTargetH1BarTime;

            return;
        }

        if (fromCurrentH1BarTime > fromTargetH1BarTime) {
            this.totalGapCount++;
            if (this.observationProfile.isM5()) {
                this.totalGapCount += this.countSkippedH1Bars(
                    this.symbols.symbolNames[fromIndex], fromTargetH1BarTime, fromCurrentH1BarTime
                );
                this.observeCaptureBoundary(fromIndex, fromCurrentH1BarTime);
            }

            this.symbols.lastDetectedH1BarTimes[fromIndex] = fromCurrentH1BarTime;
            this.symbols.pendingAnalysisH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
            this.symbols.currentH1BarTimes[fromIndex] = fromCurrentH1BarTime;

            if (fromCurrentH1BarTime > this.symbols.currentBatchH1BarTime) {
                this.symbols.currentBatchH1BarTime = fromCurrentH1BarTime;
            }

            this.symbols.setSymbolStatus(
                fromIndex,
                "GAP",
                "分析中にH1境界が変化"
            );

            return;
        }

        this.symbols.symbolRetryCounts[fromIndex]++;
        this.symbols.setSymbolStatus(
            fromIndex,
            "RETRY",
            "H1時刻の再確認待ち"
        );
    }

private:
    /** 観測対象の時間足 */
    ZigZagElliotObservationProfile *observationProfile;

    /** 通貨別の処理状態 */
    ObservationSymbolState *symbols;

    /** 欠損記録先 */
    Logger *logger;

    /** 保存開始時刻を指定しないTESTER */
    bool testerWithoutSaveWindow;

    /** 起動後に検出した欠損総数。 */
    int totalGapCount;

    /**
     * 前回確認後に通過済みとなった中間H1バー数を取得する。
     *
     * 週末など取引バーが存在しない時間は欠損へ含めない。
     *
     * @param fromSymbolName 対象シンボル名
     * @param fromPreviousBarTime 前回確認したH1バー開始時刻
     * @param fromCurrentBarTime 現在のH1バー開始時刻
     * @return 観測できなかった中間H1バー数
     */
    int countSkippedH1Bars(
        const string fromSymbolName,
        const datetime fromPreviousBarTime,
        const datetime fromCurrentBarTime
    ) {
        if (fromPreviousBarTime <= 0
                || fromCurrentBarTime <= fromPreviousBarTime
                || fromCurrentBarTime - fromPreviousBarTime
                    <= PeriodSeconds(
                        this.observationProfile.getAnchorTimeFrame()
                    )) {
            return 0;
        }

        datetime barTimes[];
        int copiedCount = CopyTime(
            fromSymbolName,
            this.observationProfile.getAnchorTimeFrame(),
            fromPreviousBarTime + 1,
            fromCurrentBarTime,
            barTimes
        );

        if (copiedCount <= 1) {
            return 0;
        }

        return copiedCount - 1;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_BAR_BOUNDARY_MQH
