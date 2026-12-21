//+------------------------------------------------------------------+
//|                                   ObservationSymbolProcessor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_SYMBOL_PROCESSOR_MQH
#define MSTNG_ZZE_OBSERVATION_SYMBOL_PROCESSOR_MQH

#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationBarBoundary.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationHistoryPreparation.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationTesterPreflight.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationTesterSaveGate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通貨ごとの分析実行区分。
 */
enum ObservationSymbolAction {
    OBSERVATION_SYMBOL_WAIT,
    OBSERVATION_SYMBOL_PREFLIGHT,
    OBSERVATION_SYMBOL_CAPTURE
};

/**
 * H1・M5観測で通貨ごとの履歴と分析対象を準備する。
 */
class ObservationSymbolProcessor {
public:
    /**
     * 通貨ごとの観測処理で共有する参照を設定する。
     */
    void configure(
        ZigZagElliotObservationProfile &fromProfile,
        ObservationSymbolState &fromSymbols,
        ObservationBarBoundary &fromBoundary,
        ObservationHistoryPreparation &fromHistory,
        M5ObservationCycleTiming &fromTiming,
        Logger &fromLogger
    ) {
        this.observationProfile = GetPointer(fromProfile);
        this.symbols = GetPointer(fromSymbols);
        this.boundary = GetPointer(fromBoundary);
        this.history = GetPointer(fromHistory);
        this.cycleTiming = GetPointer(fromTiming);
        this.logger = GetPointer(fromLogger);
    }

    /**
     * 対象通貨の履歴を確認し、M5だけに不足通知と計測を適用する。
     */
    bool isAnalysisSeriesReady(const int fromIndex) {
        return this.history.isAnalysisSeriesReady(
            fromIndex, this.symbols.symbolNames[fromIndex], this.cycleTiming, this.logger
        );
    }

    /**
     * 現在足を確認し、今回の通貨で実行すべき分析を返す。保存処理は呼出元で行う。
     */
    ObservationSymbolAction decideAction(
        const int fromIndex,
        const bool fromTesterMode,
        ObservationTesterSaveGate &fromTesterGate
    ) {
        string symbolName = this.symbols.symbolNames[fromIndex];
        ResetLastError();
        datetime currentAnchorBarTime = iTime(
            symbolName,
            this.observationProfile.getAnchorTimeFrame(),
            0
        );

        if (currentAnchorBarTime <= 0) {
            this.symbols.currentAnchorBarTimes[fromIndex] = 0;
            if (fromTesterGate.isTesterSaveWindowEnabled() && !fromTesterGate.isOpen()) {
                this.symbols.analysisReadyFlags[fromIndex] = false;
                this.symbols.testerPreflightAnchorBarTimes[fromIndex] = 0;
            }
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                this.symbols.anchorTimeFrameText + "系列を取得待ち"
            );
            this.warmUpSymbol(fromIndex);

            return OBSERVATION_SYMBOL_WAIT;
        }

        this.boundary.observeCaptureBoundary(fromIndex, currentAnchorBarTime);
        this.symbols.currentAnchorBarTimes[fromIndex] = currentAnchorBarTime;

        if (currentAnchorBarTime > this.symbols.currentBatchAnchorBarTime) {
            this.symbols.currentBatchAnchorBarTime = currentAnchorBarTime;
        }

        if (fromTesterGate.isTesterSaveWindowEnabled()
                && !fromTesterGate.isOpen()) {
            if (ObservationTesterPreflight::preparePreflight(
                    this.symbols, fromIndex, currentAnchorBarTime, fromTesterGate.getStartTime(),
                    this.isAnalysisSeriesReady(fromIndex)
                )) {
                return OBSERVATION_SYMBOL_PREFLIGHT;
            }

            return OBSERVATION_SYMBOL_WAIT;
        }

        if (fromTesterMode
                && !this.symbols.analysisReadyFlags[fromIndex]) {
            if (this.prepareInitialTester(fromIndex, currentAnchorBarTime)) {
                return OBSERVATION_SYMBOL_CAPTURE;
            }

            return OBSERVATION_SYMBOL_WAIT;
        }

        // LIVE準備中は境界を処理せず、準備完了後の現在足をbaselineにする。
        if (!fromTesterMode
                && !this.symbols.analysisReadyFlags[fromIndex]) {
            this.prepareLiveBaseline(fromIndex);

            return OBSERVATION_SYMBOL_WAIT;
        }

        return this.resolveReadyAction(fromIndex, currentAnchorBarTime, fromTesterMode);
    }

private:
    /** 観測対象の時間足 */
    ZigZagElliotObservationProfile *observationProfile;

    /** 通貨別の処理状態 */
    ObservationSymbolState *symbols;

    /** 観測足の初検出と切替 */
    ObservationBarBoundary *boundary;

    /** 履歴準備 */
    ObservationHistoryPreparation *history;

    /** M5収集の処理時間 */
    M5ObservationCycleTiming *cycleTiming;

    /** 履歴不足の記録先 */
    Logger *logger;

    /**
     * TESTERで初回分析を同じ足に繰り返さず、履歴準備後に分析対象を設定する。
     *
     * @return 今回の足を保存対象として分析する場合true
     */
    bool prepareInitialTester(const int fromIndex, const datetime fromBarTime) {
        datetime previousDetectedAnchorBarTime =
            this.symbols.lastDetectedAnchorBarTimes[fromIndex];
        this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromBarTime;
        this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = 0;

        if (previousDetectedAnchorBarTime == fromBarTime) {
            return false;
        }

        if (!this.isAnalysisSeriesReady(fromIndex)) {
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "TESTER履歴を準備中"
            );
            return false;
        }

        this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = fromBarTime;
        this.symbols.symbolRetryCounts[fromIndex] = 0;

        return true;
    }

    /**
     * LIVEで履歴が揃った時点の足を再取得し、次の足から観測を開始する。
     */
    void prepareLiveBaseline(const int fromIndex) {
        if (!this.isAnalysisSeriesReady(fromIndex)) {
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "LIVE履歴を準備中"
            );

            return;
        }

        ResetLastError();
        datetime currentAnchorBarTime = iTime(
            this.symbols.symbolNames[fromIndex],
            this.observationProfile.getAnchorTimeFrame(),
            0
        );

        if (currentAnchorBarTime <= 0) {
            this.symbols.currentAnchorBarTimes[fromIndex] = 0;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                this.symbols.anchorTimeFrameText + "系列を取得待ち"
            );

            return;
        }

        this.boundary.observeCaptureBoundary(fromIndex, currentAnchorBarTime);
        this.symbols.currentAnchorBarTimes[fromIndex] = currentAnchorBarTime;
        if (currentAnchorBarTime > this.symbols.currentBatchAnchorBarTime) {
            this.symbols.currentBatchAnchorBarTime = currentAnchorBarTime;
        }

        this.symbols.analysisReadyFlags[fromIndex] = true;
        this.symbols.lastDetectedAnchorBarTimes[fromIndex] = currentAnchorBarTime;
        this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = 0;
        this.symbols.symbolRetryCounts[fromIndex] = 0;
        this.symbols.setSymbolStatus(
            fromIndex,
            "BASE",
            "準備完了後の現在" + this.symbols.anchorTimeFrameText + "をbaselineに設定"
        );
    }

    /**
     * 準備済みの通貨で足の切替・巻き戻り・分析待ちを処理する。
     */
    ObservationSymbolAction resolveReadyAction(
        const int fromIndex,
        const datetime fromBarTime,
        const bool fromTesterMode
    ) {
        bool countPreviousGaps = !this.observationProfile.isM5()
            || this.symbols.analysisReadyFlags[fromIndex];

        if (this.symbols.lastDetectedAnchorBarTimes[fromIndex] == 0) {
            this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromBarTime;

            if (!fromTesterMode) {
                this.symbols.setSymbolStatus(
                    fromIndex,
                    "BASE",
                    "現在" + this.symbols.anchorTimeFrameText + "をbaselineに設定"
                );

                return OBSERVATION_SYMBOL_WAIT;
            }

            this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = fromBarTime;
        } else if (fromBarTime
                < this.symbols.lastDetectedAnchorBarTimes[fromIndex]) {
            this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromBarTime;
            this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = 0;
            this.symbols.symbolRetryCounts[fromIndex] = 0;
            this.symbols.setSymbolStatus(
                fromIndex,
                "ERR",
                this.symbols.anchorTimeFrameText + "時刻が過去へ移動したためbaselineを再設定"
            );

            return OBSERVATION_SYMBOL_WAIT;
        } else if (fromBarTime
                > this.symbols.lastDetectedAnchorBarTimes[fromIndex]) {
            this.boundary.handleNewBoundary(fromIndex, fromBarTime, countPreviousGaps);
        }

        if (this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] > 0) {
            return OBSERVATION_SYMBOL_CAPTURE;
        }

        if (this.symbols.symbolQueuedCounts[fromIndex] > 0) {
            this.symbols.setSymbolStatus(fromIndex, "DB", "DB保存待ち");

            return OBSERVATION_SYMBOL_WAIT;
        }

        this.symbols.setSymbolStatus(fromIndex, "WAIT", "次の" + this.symbols.anchorTimeFrameText + "待ち");

        return OBSERVATION_SYMBOL_WAIT;
    }

    /**
     * 指定通貨の履歴を共通間隔で再確認し、不足系列を取得要求する。
     *
     * @param fromIndex 対象通貨インデックス
     */
    void warmUpSymbol(const int fromIndex) {
        this.isAnalysisSeriesReady(fromIndex);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_SYMBOL_PROCESSOR_MQH
