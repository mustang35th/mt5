//+------------------------------------------------------------------+
//|                               CurrencyStrengthAllRankHistory.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_separate_window
#property indicator_buffers 16
#property indicator_plots   16
#property indicator_minimum -8.5
#property indicator_maximum -0.5
#property indicator_level1  -1.0
#property indicator_level2  -2.0
#property indicator_level3  -3.0
#property indicator_level4  -4.0
#property indicator_level5  -5.0
#property indicator_level6  -6.0
#property indicator_level7  -7.0
#property indicator_level8  -8.0
#property indicator_levelcolor clrDimGray
#property indicator_levelstyle STYLE_DOT
#property indicator_levelwidth 1

#property indicator_label1  "USD Position"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrOrange
#property indicator_style1  STYLE_SOLID
#property indicator_width1  1

#property indicator_label2  "JPY Position"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrAqua
#property indicator_style2  STYLE_SOLID
#property indicator_width2  1

#property indicator_label3  "EUR Position"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrRed
#property indicator_style3  STYLE_SOLID
#property indicator_width3  1

#property indicator_label4  "GBP Position"
#property indicator_type4   DRAW_LINE
#property indicator_color4  clrLime
#property indicator_style4  STYLE_SOLID
#property indicator_width4  1

#property indicator_label5  "AUD Position"
#property indicator_type5   DRAW_LINE
#property indicator_color5  clrDodgerBlue
#property indicator_style5  STYLE_SOLID
#property indicator_width5  1

#property indicator_label6  "NZD Position"
#property indicator_type6   DRAW_LINE
#property indicator_color6  clrHotPink
#property indicator_style6  STYLE_SOLID
#property indicator_width6  1

#property indicator_label7  "CAD Position"
#property indicator_type7   DRAW_LINE
#property indicator_color7  clrBlueViolet
#property indicator_style7  STYLE_SOLID
#property indicator_width7  1

#property indicator_label8  "CHF Position"
#property indicator_type8   DRAW_LINE
#property indicator_color8  clrBrown
#property indicator_style8  STYLE_SOLID
#property indicator_width8  1

#property indicator_label9  "USD Actual Rank"
#property indicator_type9   DRAW_NONE
#property indicator_label10 "JPY Actual Rank"
#property indicator_type10  DRAW_NONE
#property indicator_label11 "EUR Actual Rank"
#property indicator_type11  DRAW_NONE
#property indicator_label12 "GBP Actual Rank"
#property indicator_type12  DRAW_NONE
#property indicator_label13 "AUD Actual Rank"
#property indicator_type13  DRAW_NONE
#property indicator_label14 "NZD Actual Rank"
#property indicator_type14  DRAW_NONE
#property indicator_label15 "CAD Actual Rank"
#property indicator_type15  DRAW_NONE
#property indicator_label16 "CHF Actual Rank"
#property indicator_type16  DRAW_NONE

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankHistoryController.mqh>

#property version   CURRENCY_STRENGTH_ALL_RANK_HISTORY_VERSION

input CurrencyStrengthAllRankPeriod rankPeriod =
    CURRENCY_STRENGTH_ALL_RANK_PERIOD_LONG_MEDIUM;
input int historyDays = 30;
input int refreshSeconds = 15;
input int subPanelHeight = 180;
input bool highlightChartCurrencies = true;
input CurrencyStrengthRankDatabaseProfile databaseProfile =
    CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
input CurrencyStrengthVoteWeightMode voteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
const string databaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;
const bool databaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;
input bool databaseUseCommonFolder = true;

/** イベントの委譲先。 */
CurrencyStrengthAllRankHistoryController controller;

/**
 * インジケーターを初期化する。
 *
 * @return 初期化結果。
 */
int OnInit() {
    return controller.initialize(rankPeriod, historyDays, refreshSeconds, subPanelHeight,
        highlightChartCurrencies, databaseProfile, voteWeightMode, databaseFileName,
        databaseSplitByYear, databaseUseCommonFolder);
}

/**
 * インジケーターで使用したリソースを解放する。
 *
 * @param fromReason 終了理由。
 */
void OnDeinit(const int fromReason) {
    controller.shutdown();
}

/**
 * DBの全通貨順位履歴をチャート時間へ割り当てる。
 *
 * @return 計算済みバー数。
 */
int OnCalculate(
    const int ratesTotal,
    const int previousCalculated,
    const datetime &time[],
    const double &open[],
    const double &high[],
    const double &low[],
    const double &close[],
    const long &tickVolume[],
    const long &volume[],
    const int &spread[]
) {
    return controller.calculate(ratesTotal, previousCalculated, time);
}

/**
 * 画面変更・前面復帰・未解決の描画だけを扱い、DB照会は行わない。
 */
void OnTimer() {
    controller.onTimer();
}

/**
 * チャート変更時に保持した最新順位から右端の通貨ラベルを再配置する。
 *
 * @param fromEventId イベントID。
 * @param fromLongParameter long型イベント値。
 * @param fromDoubleParameter double型イベント値。
 * @param fromStringParameter string型イベント値。
 */
void OnChartEvent(
    const int fromEventId,
    const long &fromLongParameter,
    const double &fromDoubleParameter,
    const string &fromStringParameter
) {
    controller.onChartEvent(fromEventId, fromLongParameter, fromDoubleParameter, fromStringParameter);
}
