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
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * H1・M5観測で通貨ごとの履歴と分析対象を準備する。
 */
class ObservationSymbolProcessor {
public:
    /**
     * 通貨の初回準備で共有する参照を設定する。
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
     * TESTERで初回分析を同じ足に繰り返さず、履歴準備後に分析対象を設定する。
     *
     * @return 今回の足を保存対象として分析する場合true
     */
    bool prepareInitialTester(const int fromIndex, const datetime fromBarTime) {
        datetime previousDetectedH1BarTime =
            this.symbols.lastDetectedH1BarTimes[fromIndex];
        this.symbols.lastDetectedH1BarTimes[fromIndex] = fromBarTime;
        this.symbols.pendingAnalysisH1BarTimes[fromIndex] = 0;

        if (previousDetectedH1BarTime == fromBarTime) {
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

        this.symbols.pendingAnalysisH1BarTimes[fromIndex] = fromBarTime;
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
        datetime currentH1BarTime = iTime(
            this.symbols.symbolNames[fromIndex],
            this.observationProfile.getAnchorTimeFrame(),
            0
        );

        if (currentH1BarTime <= 0) {
            this.symbols.currentH1BarTimes[fromIndex] = 0;
            this.symbols.symbolRetryCounts[fromIndex]++;
            this.symbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "H1系列を取得待ち"
            );

            return;
        }

        this.boundary.observeCaptureBoundary(fromIndex, currentH1BarTime);
        this.symbols.currentH1BarTimes[fromIndex] = currentH1BarTime;
        if (currentH1BarTime > this.symbols.currentBatchH1BarTime) {
            this.symbols.currentBatchH1BarTime = currentH1BarTime;
        }

        this.symbols.analysisReadyFlags[fromIndex] = true;
        this.symbols.lastDetectedH1BarTimes[fromIndex] = currentH1BarTime;
        this.symbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
        this.symbols.symbolRetryCounts[fromIndex] = 0;
        this.symbols.setSymbolStatus(
            fromIndex,
            "BASE",
            "準備完了後の現在H1をbaselineに設定"
        );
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
};

#endif // MSTNG_ZZE_OBSERVATION_SYMBOL_PROCESSOR_MQH
