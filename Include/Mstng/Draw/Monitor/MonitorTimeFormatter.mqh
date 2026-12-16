//+------------------------------------------------------------------+
//|                                         MonitorTimeFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_TIME_FORMATTER_MQH
#define MSTNG_MONITOR_TIME_FORMATTER_MQH

#include <Mstng\Util\TimeJapanUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 監視一覧で共用する日本時刻・サーバー時刻・所要時間を組み立てる。
 */
class MonitorTimeFormatter {
public:
    /**
     * サーバー時刻を共通ルールで日本時間へ変換して表示する。
     */
    static string formatJapanTime(const datetime fromTime) {
        if (fromTime <= 0) {
            return "—";
        }

        return TimeUtil::formatYyyymmddhhmiss(TimeJapanUtil::getJapanTime(fromTime));
    }

    /**
     * 根拠時刻を変換せずに表示する。
     */
    static string formatServerTime(const datetime fromTime) {
        if (fromTime <= 0) {
            return "—";
        }

        return TimeUtil::formatYyyymmddhhmiss(fromTime);
    }

    /**
     * 未計測を区別して確認処理のミリ秒を表示する。
     */
    static string formatDuration(const double fromDurationMs) {
        if (fromDurationMs < 0) {
            return "未計測";
        }

        return StringFormat("%.1f ms", fromDurationMs);
    }
};

#endif // MSTNG_MONITOR_TIME_FORMATTER_MQH
