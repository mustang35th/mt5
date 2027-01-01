//+------------------------------------------------------------------+
//|                                  CurrencyStrengthHistoryTime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_HISTORY_TIME_MQH
#define MSTNG_CURRENCY_STRENGTH_HISTORY_TIME_MQH

#include <Mstng\Common\M5BarInterval.mqh>

/**
 * 順位履歴の検索と描画で使うM5時刻を計算する。
 */
class CurrencyStrengthHistoryTime {
public:
    /**
     * 指定時刻を含むM5足の開始時刻を返す。
     */
    static datetime floorToM5(const datetime fromTime, const int fromSeconds = M5_BAR_SECONDS) {
        if (fromTime <= 0 || fromSeconds <= 0) {
            return 0;
        }

        if (fromSeconds == M5_BAR_SECONDS) {
            return M5BarInterval::getBarTime(fromTime);
        }

        return (datetime)((long)fromTime - (long)fromTime % fromSeconds);
    }

    /**
     * 未取得の時刻を除き、M5開始時刻か確認する。
     */
    static bool isM5Start(const datetime fromTime) {
        return fromTime > 0 && M5BarInterval::getBarTime(fromTime) == fromTime;
    }

    /**
     * サーバー時刻が未取得の場合だけチャート足の時刻を使う。
     */
    static datetime target(const datetime fromFallbackTime, const int fromSeconds = M5_BAR_SECONDS) {
        datetime currentTime = TimeCurrent();
        if (currentTime <= 0) {
            currentTime = fromFallbackTime;
        }

        return floorToM5(currentTime, fromSeconds);
    }

    /**
     * 表示日数を引いた先頭に、取得元が許容する下限を適用する。
     */
    static datetime displayStart(const datetime fromTarget, const int fromDays, const datetime fromMinimum = 0) {
        long startTime = (long)fromTarget - (long)fromDays * 86400;
        if (startTime < (long)fromMinimum) {
            return fromMinimum;
        }

        return (datetime)startTime;
    }

    /**
     * 順位差の増減をたどる過去30日の開始時刻を返す。時刻0は履歴に含めない。
     */
    static datetime gapHistoryStart(const datetime fromTarget) {
        return displayStart(fromTarget, 30, M5_BAR_SECONDS);
    }

    /**
     * 両端のM5足と従来の余裕1件を含めた取得上限を返す。
     */
    static long pointLimit(const datetime fromStart, const datetime fromTarget) {
        return ((long)fromTarget - (long)fromStart) / M5_BAR_SECONDS + 2;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_HISTORY_TIME_MQH
