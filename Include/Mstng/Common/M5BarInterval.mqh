//+------------------------------------------------------------------+
//|                                                M5BarInterval.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_COMMON_M5_BAR_INTERVAL_MQH
#define MSTNG_COMMON_M5_BAR_INTERVAL_MQH

/** 観測の時刻計算・表示・DB検索で共用するM5の1枠の秒数。 */
#define M5_BAR_SECONDS 300

/**
 * 価格履歴にアクセスせず、時刻をM5の区間に対応させる。
 */
class M5BarInterval {
public:
    /**
     * 対象時刻が属するM5枠の開始時刻を返す。
     */
    static datetime getBarTime(const datetime fromTime) {
        return (datetime)((long)fromTime - (long)fromTime % M5_BAR_SECONDS);
    }
};

#endif // MSTNG_COMMON_M5_BAR_INTERVAL_MQH
