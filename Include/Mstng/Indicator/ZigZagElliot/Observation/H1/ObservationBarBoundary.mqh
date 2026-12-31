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
     * 分析前後やSnapshot固定後に基準足を読み直す。取得不能の0も従来どおり変更として返す。
     */
    static bool hasChanged(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame,
            const datetime fromTargetBar, datetime &currentBarTime) {
        datetime actualBarTime = iTime(fromSymbol, fromFrame, 0);
        if (actualBarTime == fromTargetBar) {
            return false;
        }

        currentBarTime = actualBarTime;

        return true;
    }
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
     * 新しい基準足への切替を通貨状態へ反映する。
     *
     * 前の分析待ちが残っている場合は復元不能な欠損として記録し、現在足を
     * 新しい分析対象にする。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromCurrentAnchorBarTime 新しい基準足の開始時刻
     * @param fromCountGaps 前区間を通常の欠損として集計する場合true
     */
    void handleNewBoundary(
        const int fromIndex,
        const datetime fromCurrentAnchorBarTime,
        const bool fromCountGaps
    ) {
        datetime previousBarTime =
            this.symbols.lastDetectedAnchorBarTimes[fromIndex];
        datetime pendingBarTime =
            this.symbols.pendingAnalysisAnchorBarTimes[fromIndex];
        int skippedBarCount = this.countSkippedAnchorBars(
            this.symbols.symbolNames[fromIndex],
            previousBarTime,
            fromCurrentAnchorBarTime
        );

        if (fromCountGaps && skippedBarCount > 0) {
            this.totalGapCount += skippedBarCount;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Skipped %s observations detected. symbol=%s previous=%s current=%s gaps=%d cause=BAR_SKIPPED",
                    ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5()),
                    this.symbols.symbolNames[fromIndex],
                    ObservationLogFormat::formatDateTime(previousBarTime),
                    ObservationLogFormat::formatDateTime(fromCurrentAnchorBarTime),
                    skippedBarCount
                )
            );
        }

        if (fromCountGaps && pendingBarTime > 0 && pendingBarTime < fromCurrentAnchorBarTime) {
            this.totalGapCount++;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "%s observation gap detected. symbol=%s pending=%s current=%s cause=PENDING_EXPIRED status=%s retries=%d detail=%s",
                    ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5()),
                    this.symbols.symbolNames[fromIndex],
                    ObservationLogFormat::formatDateTime(pendingBarTime),
                    ObservationLogFormat::formatDateTime(fromCurrentAnchorBarTime),
                    this.symbols.symbolStatusCodes[fromIndex],
                    this.symbols.symbolRetryCounts[fromIndex],
                    this.symbols.symbolMessages[fromIndex]
                )
            );
            this.symbols.setSymbolStatus(
                fromIndex,
                "GAP",
                "前" + this.symbols.anchorTimeFrameText + "の分析が完了せず欠損"
            );
        }

        this.observeCaptureBoundary(fromIndex, fromCurrentAnchorBarTime);
        this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromCurrentAnchorBarTime;
        this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = fromCurrentAnchorBarTime;
        this.symbols.symbolRetryCounts[fromIndex] = 0;
    }

    /**
     * TESTER事前分析中の基準足の境界変化を欠損にせず現在足へ追従する。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromCurrentAnchorBarTime 現在の基準足の開始時刻
     */
    void handleTesterPreflightBoundaryChanged(
        const int fromIndex,
        const datetime fromCurrentAnchorBarTime
    ) {
        this.observeCaptureBoundary(fromIndex, fromCurrentAnchorBarTime);
        this.symbols.analysisReadyFlags[fromIndex] = false;
        this.symbols.lastDetectedAnchorBarTimes[fromIndex] =
            fromCurrentAnchorBarTime;
        this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = 0;
        this.symbols.currentAnchorBarTimes[fromIndex] =
            fromCurrentAnchorBarTime;
        this.symbols.symbolRetryCounts[fromIndex]++;

        if (fromCurrentAnchorBarTime > 0) {
            this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] =
                fromCurrentAnchorBarTime;
        }

        if (fromCurrentAnchorBarTime > this.symbols.currentBatchAnchorBarTime) {
            this.symbols.currentBatchAnchorBarTime = fromCurrentAnchorBarTime;
        }
        this.symbols.setSymbolStatus(
            fromIndex,
            "WAIT",
            this.symbols.anchorTimeFrameText + "境界更新後にTESTER事前分析を再試行"
        );
    }

    /**
     * 分析前後に基準足の境界が変化した場合、旧対象を欠損として現在足へ進める。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromTargetAnchorBarTime 旧分析対象の基準足の開始時刻
     * @param fromCurrentAnchorBarTime 現在の基準足の開始時刻
     */
    void handleBoundaryChangedDuringAnalysis(
        const int fromIndex,
        const datetime fromTargetAnchorBarTime,
        const datetime fromCurrentAnchorBarTime
    ) {
        if (this.observationProfile.isM5() && this.testerWithoutSaveWindow
                && this.symbols.lastCapturedAnchorBarTimes[fromIndex] <= 0
                && fromCurrentAnchorBarTime > fromTargetAnchorBarTime) {
            this.handleTesterPreflightBoundaryChanged(fromIndex, fromCurrentAnchorBarTime);
            // 移行先ではまだ解析していないので、次イベントの初回試行を許可する。
            this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromTargetAnchorBarTime;

            return;
        }

        if (fromCurrentAnchorBarTime > fromTargetAnchorBarTime) {
            this.totalGapCount++;
            if (this.observationProfile.isM5()) {
                this.totalGapCount += this.countSkippedAnchorBars(
                    this.symbols.symbolNames[fromIndex], fromTargetAnchorBarTime, fromCurrentAnchorBarTime
                );
                this.observeCaptureBoundary(fromIndex, fromCurrentAnchorBarTime);
            }

            this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromCurrentAnchorBarTime;
            this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] =
                fromCurrentAnchorBarTime;
            this.symbols.currentAnchorBarTimes[fromIndex] = fromCurrentAnchorBarTime;

            if (fromCurrentAnchorBarTime > this.symbols.currentBatchAnchorBarTime) {
                this.symbols.currentBatchAnchorBarTime = fromCurrentAnchorBarTime;
            }

            this.symbols.setSymbolStatus(
                fromIndex,
                "GAP",
                "分析中に" + this.symbols.anchorTimeFrameText + "境界が変化"
            );

            return;
        }

        this.symbols.symbolRetryCounts[fromIndex]++;
        this.symbols.setSymbolStatus(
            fromIndex,
            "RETRY",
            this.symbols.anchorTimeFrameText + "時刻の再確認待ち"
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
     * 前回確認後に通過済みとなった中間の基準足数を取得する。
     *
     * 週末など取引バーが存在しない時間は欠損へ含めない。
     *
     * @param fromSymbolName 対象シンボル名
     * @param fromPreviousBarTime 前回確認した基準足の開始時刻
     * @param fromCurrentBarTime 現在の基準足の開始時刻
     * @return 観測できなかった中間の基準足数
     */
    int countSkippedAnchorBars(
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
