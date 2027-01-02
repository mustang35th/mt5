//+------------------------------------------------------------------+
//|                             CurrencyStrengthRankDeltaHistory.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_separate_window
#property indicator_buffers 7
#property indicator_plots   5
#property indicator_minimum -11.0
#property indicator_maximum 11.0
#property indicator_label1  "Rank Gap Boundary"
#property indicator_type1   DRAW_NONE
#property indicator_label2  "Zero Boundary"
#property indicator_type2   DRAW_NONE
#property indicator_label3  "Rank Gap"
#property indicator_type3   DRAW_COLOR_LINE
#property indicator_color3  clrAqua, clrHotPink, clrGray
#property indicator_width3  2
#property indicator_label4  "Base Rank"
#property indicator_type4   DRAW_NONE
#property indicator_label5  "Quote Rank"
#property indicator_type5   DRAW_NONE

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankDeltaHistory\CurrencyStrengthRankDeltaHistoryController.mqh>

#property version   CURRENCY_STRENGTH_RANK_DELTA_HISTORY_VERSION

input group "01. 履歴表示・更新"

/** 表示する順位差の集計期間。 */
input(name="表示する順位") CurrencyStrengthRankDeltaPeriod rankPeriod =
    CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM;

/** サーバーM5時刻からさかのぼる表示日数。 */
input(name="履歴の表示日数（1～366日）") int historyDays = 30;

/** サブ画面の高さ。0はMT5側のサイズを使用する。 */
input(name="サブ画面の高さ（px・0＝指定なし）") int subPanelHeight = 140;

input group "02. データ参照"

/** 同じM5時刻のLIVEを優先し、ない時刻をTESTERで補完する。 */
input(name="参照する履歴") CurrencyStrengthRankDatabaseProfile databaseProfile =
    CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;

/** 保存側と合わせるスコアの計算方式。 */
input(name="参照するスコアの計算方式") CurrencyStrengthVoteWeightMode voteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

input group "03. DB参照先"

/** 年別分割時は年なしのDBファイル名。 */
input(name="DBファイル名（年なし）") string databaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;

/** 年別の履歴DBを使用する。 */
const bool databaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;

/** MT5共通フォルダ内のDBを使用する。テスターでは必須。 */
input(name="MT5共通フォルダから読み込む") bool databaseUseCommonFolder = true;

input group "04. 順位文字"

/** 順位差1を1目盛りとする、線と順位文字の距離。上下共通。 */
input(name="線からの距離（目盛り）") double rankLabelGapUnits = 0.5;

/** このサブ画面の状態と描画処理。 */
CurrencyStrengthRankDeltaHistoryController gController;

/**
 * 入力値を渡し、履歴と描画を準備する。
 */
int OnInit() {
    return gController.onInit(rankPeriod, historyDays, subPanelHeight, databaseProfile,
        voteWeightMode, databaseFileName, databaseSplitByYear, databaseUseCommonFolder, rankLabelGapUnits);
}

/**
 * タイマーと描画、履歴を解放する。
 */
void OnDeinit(const int fromReason) {
    gController.onDeinit(fromReason);
}

/**
 * 時刻列と保存済みM5履歴から、必要な範囲だけ表示を更新する。
 */
int OnCalculate(
    const int ratesTotal, const int previousCalculated, const datetime &time[],
    const double &open[], const double &high[], const double &low[], const double &close[],
    const long &tickVolume[], const long &volume[], const int &spread[]
) {
    return gController.onCalculate(ratesTotal, previousCalculated, time);
}

/**
 * 保留描画と存在確認を処理する。
 */
void OnTimer() {
    gController.onTimer();
}

/**
 * 再読込と表示範囲の変更を通知する。
 */
void OnChartEvent(const int fromEventId, const long &fromLongValue,
    const double &fromDoubleValue, const string &fromStringValue) {
    gController.onChartEvent(fromEventId, fromLongValue, fromDoubleValue, fromStringValue);
}
