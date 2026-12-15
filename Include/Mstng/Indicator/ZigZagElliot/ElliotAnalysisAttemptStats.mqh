//+------------------------------------------------------------------+
//|                                   ElliotAnalysisAttemptStats.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH
#define MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH

#include <Mstng\Indicator\ZigZagElliot\ElliotUpdateResult.mqh>

/**
 * 通常タイマーとOnCalculate補完の分析試行を定期ログの区間ごとに集計する。
 */
class ElliotAnalysisAttemptStats {
public:
    /**
     * 再初期化時に実行元と集計値を破棄する。
     */
    void reset() {
        this.inFallback = false;
        this.resetAttempts();
    }

    /**
     * 実行期限を満たし、補完を開始する直前に一度だけ呼ぶ。
     */
    void beginFallback() {
        this.inFallback = true;
    }

    /**
     * 同じ状態のログを抑制しても、実際の分析試行数と合計時間は保持する。
     */
    void recordAttempt(const ElliotUpdateResult fromResult, const ulong fromElapsed) {
        if (!this.inFallback) {
            this.regularCount++;
            this.regularUs += fromElapsed;
            return;
        }

        this.inFallback = false;
        this.fallbackCount++;
        this.fallbackUs += fromElapsed;
        if (fromResult == updateNewBar) {
            this.processedCount++;
        } else if (fromResult == updateRankExpired) {
            this.expiredCount++;
        } else if (ElliotUpdateStatus::shouldRetryM1(fromResult)) {
            this.waitCount++;
        } else if (fromResult == updateRetry) {
            this.retryCount++;
        } else if (fromResult == updatePreparing) {
            this.preparingCount++;
        }
    }

    /**
     * 前の定期ログ以降の試行を返す。待機中の足や重複抑制の状態は維持する。
     */
    string takeAttemptLog(const long fromChartId) {
        string detail = StringFormat(
            " chart=%I64d regular=%d regularUs=%I64d fallback=%d fallbackUs=%I64d processed=%d expired=%d waiting=%d retry=%d preparing=%d",
            fromChartId, this.regularCount, (long)this.regularUs, this.fallbackCount, (long)this.fallbackUs,
            this.processedCount, this.expiredCount, this.waitCount, this.retryCount, this.preparingCount);
        this.resetAttempts();

        return detail;
    }

private:
    /** 次の終了記録が補完分析の場合true。 */
    bool inFallback;

    /** 通常分析の試行回数。 */
    int regularCount;

    /** 通常分析の合計マイクロ秒。 */
    ulong regularUs;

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
     * 次の集計区間に向けて回数と所要時間を初期化する。
     */
    void resetAttempts() {
        this.regularCount = 0;
        this.regularUs = 0;
        this.fallbackCount = 0;
        this.fallbackUs = 0;
        this.processedCount = 0;
        this.expiredCount = 0;
        this.waitCount = 0;
        this.retryCount = 0;
        this.preparingCount = 0;
    }
};

#endif // MSTNG_ELLIOT_ANALYSIS_ATTEMPT_STATS_MQH
