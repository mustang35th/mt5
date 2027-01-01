//+------------------------------------------------------------------+
//|                            CurrencyStrengthHistoryTimingBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_HISTORY_TIMING_BASE_MQH
#define MSTNG_CURRENCY_STRENGTH_HISTORY_TIMING_BASE_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 順位履歴の処理別に回数・合計・最長時間をマイクロ秒で集計する。
 */
struct CurrencyStrengthHistoryCost {
    /** 呼出回数。 */
    uint count;

    /** 累計時間。 */
    ulong total;

    /** 最長時間。 */
    ulong maximum;

    /**
     * 完了した処理を集計する。
     */
    void record(const ulong fromStart) {
        ulong elapsed = GetMicrosecondCount() - fromStart;
        this.count++;
        this.total += elapsed;
        if (elapsed > this.maximum) {
            this.maximum = elapsed;
        }
    }

    /**
     * ログ用に回数・合計・最長時間をまとめる。
     */
    string summary() const {
        return StringFormat("%u/%I64u/%I64u", this.count, this.total, this.maximum);
    }
};

/**
 * 同じ銘柄の長中期・中短期を区別して5分間の負荷を記録する。
 */
class CurrencyStrengthHistoryTimingBase {
public:
    /**
     * 初期化前の終了に備えて未使用にする。
     */
    CurrencyStrengthHistoryTimingBase() {
        this.started = 0;
    }

    /** 履歴更新全体。 */
    CurrencyStrengthHistoryCost history;

    /** 表示バッファの更新。 */
    CurrencyStrengthHistoryCost buffers;

    /** 描画と再描画要求の反映。 */
    CurrencyStrengthHistoryCost display;

    /** 履歴更新失敗回数。 */
    uint failures;

    /** 正常取得したが対象M5順位が揃わない回数。 */
    uint missing;

    /** 非表示または画面変更の集約による描画保留回数。 */
    uint deferred;

    /** DBの変更なしによる検索省略回数。 */
    uint unchanged;

protected:
    /**
     * 初期化時に計測を開始する。
     */
    void resetHistory() {
        ZeroMemory(this.history);
        ZeroMemory(this.buffers);
        ZeroMemory(this.display);
        this.failures = 0;
        this.missing = 0;
        this.deferred = 0;
        this.unchanged = 0;
        this.started = GetTickCount64();
    }

    /**
     * 通常は5分経過後、終了時は未報告分も対象にする。
     */
    bool shouldReport(const ulong fromNow, const bool fromForce) const {
        return this.started != 0 && (fromForce || fromNow - this.started >= 300000);
    }

    /** 集計開始時刻（ミリ秒）。 */
    ulong started;
};

#endif // MSTNG_CURRENCY_STRENGTH_HISTORY_TIMING_BASE_MQH
