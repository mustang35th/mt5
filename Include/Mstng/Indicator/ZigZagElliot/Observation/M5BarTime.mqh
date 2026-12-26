//+------------------------------------------------------------------+
//|                                                    M5BarTime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_M5_BAR_TIME_MQH
#define MSTNG_ZIGZAG_ELLIOT_M5_BAR_TIME_MQH

#include <Mstng\Common\M5BarInterval.mqh>

/**
 * 通貨強弱の待機・保存観測で使用するM5の時刻計算。
 * 市場時刻の取得や休場をまたぐ履歴検索は行わない。
 */
class M5BarTime {
public:
    /**
     * M5の1枠の秒数を返す。
     */
    static int seconds() {
        return M5_BAR_SECONDS;
    }

    /**
     * 対象時刻のM5枠番号を返す。
     */
    static long getSlot(const datetime fromTime) {
        return (long)fromTime / M5BarTime::seconds();
    }

    /**
     * 対象時刻が属するM5枠の開始時刻を返す。
     */
    static datetime getBarTime(const datetime fromTime) {
        return (datetime)(M5BarTime::getSlot(fromTime) * M5BarTime::seconds());
    }

    /**
     * 指定された境界時刻のちょうど1枠前を返す。欠測時も過去の記録を探して遡らない。
     */
    static datetime getPreviousBarTime(const datetime fromBarTime) {
        return (datetime)((long)fromBarTime - M5BarTime::seconds());
    }

    /**
     * 未取得の0を除き、M5の開始時刻であればtrue。
     */
    static bool isBarTime(const datetime fromTime) {
        return fromTime > 0 && fromTime == M5BarTime::getBarTime(fromTime);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_M5_BAR_TIME_MQH
