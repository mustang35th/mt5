//+------------------------------------------------------------------+
//|                                   CurrencyStrengthPeriodData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PERIOD_DATA_MQH
#define MSTNG_CURRENCY_STRENGTH_PERIOD_DATA_MQH

/**
 * 一集計期間の通貨順位と順位差を保持する。
 */
struct CurrencyStrengthPeriodData {
    /** 両通貨の順位が有効な場合true。 */
    bool valid;

    /** 直前M5との比較が有効な場合true。 */
    bool comparable;

    /** 基軸通貨順位。 */
    int baseRank;

    /** 決済通貨順位。 */
    int quoteRank;

    /** 決済通貨順位から基軸通貨順位を引いた値。 */
    int gap;

    /** 直前M5からの順位差の増減。 */
    int delta;

    /**
     * 未取得状態で初期化する。
     */
    CurrencyStrengthPeriodData() {
        this.clear();
    }

    /**
     * 有効状態と比較状態を解除する。
     */
    void clear() {
        this.valid = false;
        this.comparable = false;
        this.baseRank = 0;
        this.quoteRank = 0;
        this.gap = 0;
        this.delta = 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PERIOD_DATA_MQH
