//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH

#include <MstngM5Ea\Config\M5EaConfig.mqh>

/**
 * 対象銘柄の範囲。全通貨の起動は明示的に選択する。
 */
enum ZigZagElliotEaScope {
    ZIGZAG_ELLIOT_CHART_SYMBOL = 0, // チャート通貨
    ZIGZAG_ELLIOT_ALL_SYMBOLS = 1   // 全28通貨
};

/**
 * チャートの基準足に対応する既存EAへ渡す入力。
 * ロット・最大初期SL・テスター開始日時は各時間足で同じ値を使用する。
 */
struct ZigZagElliotEaConfig {
    /** 共通取引設定とM5固有の通貨強弱・SL設定。 */
    M5EaSettings settings;

    /** M15の上位足補正。 */
    bool directionCorrectionEnabled;

    /** M15判定時のH4 FE上限。 */
    double h4Limit;

    /** M15判定時のH1 FE上限。 */
    double h1Limit;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
