//+------------------------------------------------------------------+
//|                           M5ObservationCaptureMetricsBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_M5_OBSERVATION_CAPTURE_METRICS_BUILDER_MQH
#define MSTNG_ZZE_M5_OBSERVATION_CAPTURE_METRICS_BUILDER_MQH

#include <Mstng\Database\Entity\Observation\ZigZagElliotObservationCaptureMetricsEntity.mqh>

/**
 * M5観測の分析時間・試行回数と、検出からSnapshot生成完了までの取得品質を記録する。
 */
class M5ObservationCaptureMetricsBuilder {
public:
    /**
     * 気配情報を設定する前に分析結果を初期化する。
     */
    static void prepare(const ulong fromAnalysisElapsed, const long fromAttemptCount,
            ZigZagElliotObservationCaptureMetricsEntity &fromMetrics) {
        ZeroMemory(fromMetrics);
        fromMetrics.hasAnalysisElapsedMs = true;
        fromMetrics.analysisElapsedMs = (long)fromAnalysisElapsed;
        fromMetrics.hasAnalysisAttemptCount = true;
        fromMetrics.analysisAttemptCount = fromAttemptCount;
    }

    /**
     * 足の再確認後、気配情報を保持して取得時刻と経過時間を確定する。
     * 検出時と対象足が異なる場合は経過時間を欠測とする。
     */
    static void complete(const datetime fromTargetBar, const datetime fromDetectedBar,
            const ulong fromDetectedTick, ZigZagElliotObservationCaptureMetricsEntity &fromMetrics) {
        long captureMarketTime = (long)TimeCurrent();
        ulong captureFinishedTick = GetTickCount64();

        fromMetrics.hasCaptureMarketTime = captureMarketTime > 0;
        fromMetrics.captureMarketTime = captureMarketTime;
        fromMetrics.hasCaptureElapsedMs = fromDetectedBar == fromTargetBar;
        fromMetrics.captureElapsedMs = (long)(captureFinishedTick - fromDetectedTick);
    }
};

#endif // MSTNG_ZZE_M5_OBSERVATION_CAPTURE_METRICS_BUILDER_MQH
