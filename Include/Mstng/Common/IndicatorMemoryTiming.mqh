//+------------------------------------------------------------------+
//|                                        IndicatorMemoryTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MEMORY_TIMING_MQH
#define MSTNG_INDICATOR_MEMORY_TIMING_MQH

#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * ローカル7時・19時前後の端末計測と照合するため、プログラム別の使用量とタイマー負荷を集計する。
 * MQL5の使用量は端末のワーキングセットとは別の値。処理時間にログ出力を含めない。
 */
class IndicatorMemoryTiming {
public:
    /**
     * タイマー終了時点で集計し、直前の区間を含む最初の呼び出しと以降の10秒枠で報告する。
     * @param fromStart タイマー開始時のマイクロ秒。
     */
    static void recordTimer(const ulong fromStart) {
        static datetime lastTime = 0;
        static datetime nextReport = 0;
        static int calls = 0;
        static ulong totalUs = 0;
        static ulong maxUs = 0;
        ulong elapsed = GetMicrosecondCount() - fromStart;
        datetime now = TimeLocal();
        if (!inWindow(now) || Util::isStrategyTester()) {
            lastTime = 0;

            return;
        }

        // 休止や時計逆行をまたいだ統計は持ち越さない。
        if (lastTime == 0 || now < lastTime || now - lastTime > 60) {
            nextReport = 0;
            calls = 0;
            totalUs = 0;
            maxUs = 0;
        }

        lastTime = now;
        calls++;
        totalUs += elapsed;
        if (elapsed > maxUs) {
            maxUs = elapsed;
        }

        if (now < nextReport) {
            return;
        }

        long chart = ChartID();
        Logger logger(LOG_INFO);
        logger.info(__FUNCTION__, StringFormat(
            "INDICATOR_MEMORY chart=%I64d usedMB=%I64d calls=%d totalUs=%I64u maxUs=%I64u",
            chart, MQLInfoInteger(MQL_MEMORY_USED), calls, totalUs, maxUs));
        calls = 0;
        totalUs = 0;
        maxUs = 0;
        int delaySeconds = 10 - (int)((now + 10 - chart % 10) % 10);
        nextReport = now + delaySeconds;
    }

    /**
     * 端末別の計測と同じ06:40～07:16、18:40～19:16を対象とする。終了時刻は含めない。
     */
    static bool inWindow(const datetime fromTime) {
        long seconds = fromTime % (12 * 3600);

        return seconds >= 6 * 3600 + 40 * 60 && seconds < 7 * 3600 + 16 * 60;
    }
};

#endif
