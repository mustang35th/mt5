//+------------------------------------------------------------------+
//|                                  CurrencyStrengthRankHistory.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_separate_window
#property indicator_buffers 8
#property indicator_plots   6
#property indicator_minimum -9.5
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

#property indicator_label1  "Base Rank"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrWhite
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

#property indicator_label2  "Quote Rank"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrWhite
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

#property indicator_label3  "Base Actual Rank"
#property indicator_type3   DRAW_NONE

#property indicator_label4  "Quote Actual Rank"
#property indicator_type4   DRAW_NONE

#property indicator_label5  "Rank Signal"
#property indicator_type5   DRAW_COLOR_LINE
#property indicator_color5  clrAqua, clrHotPink, clrDimGray, clrTeal, C'128,50,90'
#property indicator_style5  STYLE_SOLID
#property indicator_width5  5

#property indicator_label6  "Rank Gap Base;Rank Gap Quote"
#property indicator_type6   DRAW_FILLING
#property indicator_color6  C'0,51,51', C'51,21,36'

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthRankHistoryController.mqh>

#property version   CURRENCY_STRENGTH_RANK_HISTORY_VERSION

input group "01. 履歴表示・更新"

/** サブ画面へ表示する通貨強弱順位の期間。 */
input(name="表示する順位") CurrencyStrengthRankPeriod rankPeriod =
    CURRENCY_STRENGTH_RANK_PERIOD_LONG_MEDIUM;

/** 現在のサーバーM5時刻からさかのぼる表示日数。DBの保存・削除には影響しない。 */
input(name="履歴の表示日数（1～366日）") int historyDays = 30;

/** サブ画面の高さ。0は高さを指定せず、MT5側のサイズを使用する。 */
input(name="サブ画面の高さ（px・0＝指定なし）") int subPanelHeight = 120;

/** M15は長中期の順位差2以上または端順位で成立を表示する。その他のH1未満は両期間の準備・成立、H1以上は長中期の順位差4以上または端順位で成立を表示し、同時表示時は最上段を優先する。 */
input(name="メインチャートに強弱帯を表示") bool rankAndRibbonVisible = true;

input group "02. データ参照"

/** 参照する保存済み履歴。LIVE優先では同じM5時刻にLIVEがない場合だけテスター履歴を使用する。 */
input(name="参照する履歴") CurrencyStrengthRankDatabaseProfile databaseProfile =
    CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;

/** 保存済みの加重・均等データの選択。保存側の計算方式に合わせる。 */
input(name="参照するスコアの計算方式") CurrencyStrengthVoteWeightMode voteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

input group "03. DB参照先"

/** 年別分割時の年付与前のDBファイル名。保存側の設定に合わせる。 */
input(name="DBファイル名（年なし）") string databaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;

/** 保存側と共通の年別DBを参照する。 */
const bool databaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;

/** MT5共通フォルダ内のDBを参照する場合true。保存側の設定に合わせ、テスターでは必須。 */
input(name="MT5共通フォルダから読み込む") bool databaseUseCommonFolder = true;

/** 通貨ペア順位履歴のイベント処理。 */
CurrencyStrengthRankHistoryController controller;

/**
 * インジケータを初期化する。
 *
 * @return 初期化結果。
 */
int OnInit() {
    return controller.initialize(rankPeriod, historyDays, subPanelHeight, rankAndRibbonVisible,
        databaseProfile, voteWeightMode, databaseFileName, databaseSplitByYear, databaseUseCommonFolder);
}

/**
 * インジケータで使用したリソースを解放する。
 *
 * @param reason 終了理由。
 */
void OnDeinit(const int reason) {
    controller.shutdown();
}

/**
 * DBの順位履歴をチャート時間へ割り当てる。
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
 * 通常チャートで10秒ごとに帯の表示・描画担当を確認し、マウスイベントとラベル描画を再試行する。
 * 画面変更・新足・履歴変更時の更新は各イベントで行う。
 */
void OnTimer() {
    controller.onTimer();
}

/**
 * 帯の詳細表示・再読込ボタンの操作と、チャート変更時のラベル・帯の再配置を処理する。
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
