//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH

#include <MstngEaCommon\Config\EaIndicatorSettings.mqh>

/**
 * 対象銘柄の範囲。全通貨の起動は明示的に選択する。
 */
enum ZigZagElliotEaScope {
    ZIGZAG_ELLIOT_CHART_SYMBOL = 0, // チャート通貨
    ZIGZAG_ELLIOT_ALL_SYMBOLS = 1   // 全28通貨
};

/**
 * すべての時間足に同じ値を渡す取引設定。
 */
struct ZigZagElliotEaTradeSettings {
    /** 固定ロット。 */
    double lotSize;

    /** 許容する最大初期SL幅。 */
    double maxInitialStopLossPips;

    /** Testerだけで使用する売買開始日時。0は日時制限なし。 */
    datetime testerTradeStartTime;
};

/**
 * M5のSLの入力。
 */
struct ZigZagElliotEaM5Settings {
    /** 初期SLのZigZag基準点からの余白。 */
    double initialStopLossBufferPips;

    /** トレイルSLの確定ZigZagからの余白。 */
    double trailStopLossBufferPips;
};

/**
 * 統合EAの入力を戦略別に保持する。
 */
struct ZigZagElliotEaConfig {
    /** 共通取引設定。 */
    ZigZagElliotEaTradeSettings trade;

    /** 通常版のエントリー条件と順位DBの参照先。 */
    EaIndicatorSettings indicator;

    /** M5専用の入力。 */
    ZigZagElliotEaM5Settings m5;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
