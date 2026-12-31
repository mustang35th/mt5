//+------------------------------------------------------------------+
//|                                 ZigZagElliotTimeFrameColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_TIME_FRAME_COLUMNS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_TIME_FRAME_COLUMNS_MQH

/**
 * アラートと観測で列順・制約が等しい時間足テーブルの定義を組み立てる。
 */
class ZigZagElliotTimeFrameColumns {
public:
    /**
     * 波動方向・状態の列を追加する。
     */
    static void appendWave(string &fromSql) {
        fromSql += "is_buy INTEGER NOT NULL CHECK(is_buy IN (0, 1)),";
        fromSql += "buy_sell_label TEXT NOT NULL,";
        fromSql += "wave_count INTEGER NOT NULL,";
        fromSql += "latest_wave_index INTEGER NOT NULL,";
        fromSql += "is_wave_confirmed INTEGER NOT NULL ";
        fromSql += "CHECK(is_wave_confirmed IN (0, 1)),";
        fromSql += "is_wave_motive INTEGER NOT NULL ";
        fromSql += "CHECK(is_wave_motive IN (0, 1)),";
        fromSql += "is_wave_uptrend INTEGER NOT NULL ";
        fromSql += "CHECK(is_wave_uptrend IN (0, 1)),";
        fromSql += "wave_trend_label TEXT NOT NULL,";
        fromSql += "previous_last_elliot_label TEXT NOT NULL,";
    }

    /**
     * 最新波動と副次波の列を追加する。
     */
    static void appendLatestWave(string &fromSql) {
        fromSql += "latest_elliot_index INTEGER NOT NULL,";
        fromSql += "latest_elliot_label TEXT NOT NULL,";
        fromSql += "latest_sub_elliot_index INTEGER NOT NULL,";
        fromSql += "latest_sub_elliot_label TEXT NOT NULL,";
    }

    /**
     * 価格・オシレーターの列を追加する。
     */
    static void appendIndicators(string &fromSql) {
        fromSql += "previous_open REAL NOT NULL,";
        fromSql += "previous_high REAL NOT NULL,";
        fromSql += "previous_low REAL NOT NULL,";
        fromSql += "previous_close REAL NOT NULL,";
        fromSql += "current_open REAL NOT NULL,";
        fromSql += "current_high REAL NOT NULL,";
        fromSql += "current_low REAL NOT NULL,";
        fromSql += "current_close REAL NOT NULL,";
        fromSql += "is_fibo_expansion_available INTEGER NOT NULL ";
        fromSql += "CHECK(is_fibo_expansion_available IN (0, 1)),";
        fromSql += "fe618_price REAL NOT NULL,";
        fromSql += "fe1000_price REAL NOT NULL,";
        fromSql += "fe1272_price REAL NOT NULL,";
        fromSql += "fe1618_price REAL NOT NULL,";
        fromSql += "fe2000_price REAL NOT NULL,";
        fromSql += "distance_to_fe2000_pips REAL NOT NULL,";
        fromSql += "oscillator_count INTEGER NOT NULL,";
        fromSql += "is_oscillator_buy INTEGER NOT NULL ";
        fromSql += "CHECK(is_oscillator_buy IN (0, 1)),";
        fromSql += "stochastic_main_order INTEGER NOT NULL,";
        fromSql += "stochastic_main_order_text TEXT NOT NULL,";
        fromSql += "stochastic_main_direction_text TEXT NOT NULL,";
        fromSql += "stochastic_short_count INTEGER NOT NULL,";
        fromSql += "stochastic_short_main REAL NOT NULL,";
        fromSql += "stochastic_short_signal REAL NOT NULL,";
        fromSql += "stochastic_middle_count INTEGER NOT NULL,";
        fromSql += "stochastic_middle_main REAL NOT NULL,";
        fromSql += "stochastic_middle_signal REAL NOT NULL,";
        fromSql += "stochastic_long_count INTEGER NOT NULL,";
        fromSql += "stochastic_long_main REAL NOT NULL,";
        fromSql += "stochastic_long_signal REAL NOT NULL,";
        fromSql += "gmma_trend_count INTEGER NOT NULL,";
        fromSql += "gmma_cross_count INTEGER NOT NULL,";
        fromSql += "ema30 REAL NOT NULL,";
        fromSql += "ema60 REAL NOT NULL,";
        fromSql += "ema30_ema60_diff_pips REAL NOT NULL,";
        fromSql += "atr14_pips REAL NOT NULL,";
    }

    /**
     * EMA200の列を追加する。
     */
    static void appendEma200(string &fromSql) {
        fromSql += "ema200_close1 REAL NOT NULL,";
        fromSql += "ema200_shift1 REAL NOT NULL,";
        fromSql += "ema200_compare REAL NOT NULL,";
        fromSql += "ema200_slope_pips REAL NOT NULL,";
        fromSql += "ema200_close_diff_pips REAL NOT NULL,";
        fromSql += "ema200_close_position INTEGER NOT NULL,";
        fromSql += "ema200_slope_direction INTEGER NOT NULL,";
        fromSql += "ema200_up_count INTEGER NOT NULL,";
        fromSql += "ema200_down_count INTEGER NOT NULL,";
        fromSql += "ema200_trend_count INTEGER NOT NULL,";
        fromSql += "is_ema200_buy INTEGER NOT NULL CHECK(is_ema200_buy IN (0, 1)),";
        fromSql += "is_ema200_sell INTEGER NOT NULL CHECK(is_ema200_sell IN (0, 1)),";
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_TIME_FRAME_COLUMNS_MQH
