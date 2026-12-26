//+------------------------------------------------------------------+
//|                                   ElliotAnalysisAttemptStats.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH
#define MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>

/**
 * 通常タイマーとOnCalculate補完の分析試行を定期ログの区間ごとに集計する。
 */
class ElliotAnalysisAttemptStats {
public:
    /**
     * 再初期化時と定期ログの出力時に集計値を破棄する。
     */
    void reset() {
        this.regularCount = 0;
        this.regularUs = 0;
        this.regularProcessed = 0;
        this.regularExpired = 0;
        this.regularWaiting = 0;
        this.regularRetry = 0;
        this.regularPreparing = 0;
        this.fallbackCount = 0;
        this.fallbackUs = 0;
        this.processedCount = 0;
        this.expiredCount = 0;
        this.waitCount = 0;
        this.retryCount = 0;
        this.preparingCount = 0;
    }

    /**
     * 同じ状態のログを抑制しても、実際の分析試行数と合計時間は保持する。
     */
    void recordAttempt(const ElliotAnalysisSource fromSource, const ElliotUpdateResult fromResult,
            const ulong fromElapsed) {
        if (fromSource == analysisTester) {
            return;
        }

        if (fromSource == analysisTimer) {
            this.regularCount++;
            this.regularUs += fromElapsed;
            this.recordResult(fromResult, this.regularProcessed, this.regularExpired,
                this.regularWaiting, this.regularRetry, this.regularPreparing);

            return;
        }

        this.fallbackCount++;
        this.fallbackUs += fromElapsed;
        this.recordResult(fromResult, this.processedCount, this.expiredCount,
            this.waitCount, this.retryCount, this.preparingCount);
    }

    /**
     * 前の定期ログ以降の試行を返す。待機中の足や重複抑制の状態は維持する。
     */
    string takeAttemptLog(const long fromChartId) {
        string detail = StringFormat(
            " chart=%I64d regular=%d regularUs=%I64d fallback=%d fallbackUs=%I64d processed=%d expired=%d waiting=%d retry=%d preparing=%d",
            fromChartId, this.regularCount, (long)this.regularUs, this.fallbackCount, (long)this.fallbackUs,
            this.processedCount, this.expiredCount, this.waitCount, this.retryCount, this.preparingCount);
        detail += StringFormat(" regularProcessed=%d regularExpired=%d regularWaiting=%d regularRetry=%d regularPreparing=%d",
            this.regularProcessed, this.regularExpired, this.regularWaiting, this.regularRetry, this.regularPreparing);
        this.reset();

        return detail;
    }

private:
    /** 通常分析の試行回数。 */
    int regularCount;

    /** 通常分析の合計マイクロ秒。 */
    ulong regularUs;

    /** 通常分析の新規足判定完了回数。 */
    int regularProcessed;

    /** 通常分析の期限終了回数。 */
    int regularExpired;

    /** 通常分析の順位・補正待ち回数。 */
    int regularWaiting;

    /** 通常分析の再試行要求回数。 */
    int regularRetry;

    /** 通常分析の準備待ち回数。 */
    int regularPreparing;

    /** 補完分析の試行回数。 */
    int fallbackCount;

    /** 補完分析の合計マイクロ秒。 */
    ulong fallbackUs;

    /** 補完で新規足の判定を終えた回数。 */
    int processedCount;

    /** 補完中の順位待機期限終了回数。 */
    int expiredCount;

    /** 補完で順位・補正待ちになった回数。 */
    int waitCount;

    /** 補完で分析の再試行が必要になった回数。 */
    int retryCount;

    /** 補完でデータの準備を待った回数。 */
    int preparingCount;

    /**
     * 通常と補完に同じ分類を適用し、従来の補完カウンターは独立させる。
     */
    void recordResult(const ElliotUpdateResult fromResult, int &toProcessedCount, int &toExpiredCount,
            int &toWaitCount, int &toRetryCount, int &toPreparingCount) {
        if (fromResult == updateNewBar) {
            toProcessedCount++;
        } else if (fromResult == updateRankExpired) {
            toExpiredCount++;
        } else if (ElliotUpdateStatus::shouldRetryM1(fromResult) || fromResult == updateSignalRestoreWaiting) {
            toWaitCount++;
        } else if (fromResult == updateRetry) {
            toRetryCount++;
        } else if (fromResult == updatePreparing) {
            toPreparingCount++;
        }
    }
};

#endif // MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH
