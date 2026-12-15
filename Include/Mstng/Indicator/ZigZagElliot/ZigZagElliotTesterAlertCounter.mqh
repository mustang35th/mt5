//+------------------------------------------------------------------+
//|                               ZigZagElliotTesterAlertCounter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TESTER_ALERT_COUNTER_MQH
#define MSTNG_ZIGZAG_ELLIOT_TESTER_ALERT_COUNTER_MQH

#include <Arrays\ArrayLong.mqh>

/**
 * テスターの実行中に保存できたAlertと、そのうちENTRYが成立した件数を保持する。
 * 同一IDの保存通知は最初の一度だけ集計し、通知順には依存しない。
 */
class ZigZagElliotTesterAlertCounter {
public:
    /**
     * 未集計の状態で開始する。
     */
    ZigZagElliotTesterAlertCounter() {
        this.reset();
    }

    /**
     * 保存済みIDとENTRY件数を同時に初期化する。
     */
    void reset() {
        this.savedIds.Clear();
        this.entryCount = 0;
    }

    /**
     * 有効な新規IDだけを集計する。ID保持に失敗した場合は再試行できるよう件数を維持する。
     */
    bool record(const long fromAlertId, const bool fromIsEntry) {
        if (fromAlertId <= 0 || this.savedIds.SearchLinear(fromAlertId) >= 0) {
            return true;
        }

        if (!this.savedIds.Add(fromAlertId)) {
            return false;
        }

        if (fromIsEntry) {
            this.entryCount++;
        }

        return true;
    }

    /**
     * 保存した一意なAlert IDの件数を返す。
     */
    int getAlertCount() const {
        return this.savedIds.Total();
    }

    /**
     * 保存したAlertのうちENTRYが成立した件数を返す。
     */
    int getEntryCount() const {
        return this.entryCount;
    }

private:
    /** 今回の初期化以降に保存成功を確認したAlert ID。 */
    CArrayLong savedIds;

    /** 保存成功した一意なENTRYの件数。 */
    int entryCount;
};

#endif
