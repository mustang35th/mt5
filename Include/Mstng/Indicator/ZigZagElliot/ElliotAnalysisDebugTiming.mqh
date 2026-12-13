//+------------------------------------------------------------------+
//|                                    ElliotAnalysisDebugTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_ANALYSIS_DEBUG_TIMING_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_ANALYSIS_DEBUG_TIMING_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 通常版の分析更新で、DEBUG有効時だけ開始・終了時刻と経過時間を記録する。
 */
class ElliotAnalysisDebugTiming {
public:
    /**
     * 通貨強弱の更新後、分析準備に入る前に計測を開始する。
     */
    void begin(Logger &fromLogger, const string fromMethod) {
        this.enabled = fromLogger.isDebugOutputEnabled();
        if (!this.enabled) {
            return;
        }

        this.startTime = GetTickCount();
        fromLogger.debug(
            fromMethod,
            StringFormat(
                "▼▼▼▼▼　Start Time: %s (MS: %d)",
                TimeToString(TimeCurrent(), TIME_SECONDS),
                this.startTime
            )
        );
    }

    /**
     * 分析と描画が完了した場合だけ、開始ログと同じ呼び出し元で出力する。
     */
    void finish(Logger &fromLogger, const string fromMethod) {
        if (!this.enabled) {
            return;
        }

        long endTime = GetTickCount();
        long elapsedTime = endTime - this.startTime;
        fromLogger.debug(
            fromMethod,
            StringFormat(
                "　　　　　　　End Time: %s (MS: %d)",
                TimeToString(TimeCurrent(), TIME_SECONDS),
                endTime
            )
        );
        fromLogger.debug(
            fromMethod,
            StringFormat(
                "▲▲▲▲▲　Total Elapsed Time: %d ms (%.3f seconds)",
                elapsedTime,
                (double)elapsedTime / 1000.0
            )
        );
    }

private:
    /** 今回の分析開始時にDEBUGが有効だった場合true。 */
    bool enabled;

    /** 開始時のミリ秒単位のカウント。 */
    long startTime;
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_ANALYSIS_DEBUG_TIMING_MQH
