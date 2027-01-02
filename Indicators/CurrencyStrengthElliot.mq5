//+------------------------------------------------------------------+
//|                                       CurrencyStrengthElliot.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_label1  "CurrencyStrengthHidden"
#property indicator_type1   DRAW_NONE

#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Database\DatabaseDestination.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotController.mqh>
#include <Mstng\Util\Util.mqh>

#property version   CURRENCY_STRENGTH_ELLIOT_VERSION

input group "01. 画面表示"

/** 長中期と中短期の順位を接続する比較パネルを表示する場合true。 */
input(name="順位比較を表示") bool showRankComparison = true;

/** 通貨順位比較の左に、地域の平均順位比較も表示する場合true。 */
input(name="地域順位比較を表示（順位比較ON時）") bool showRegionRankComparison = true;

/** MN1からM5までの時間足別スコア列を表示する場合true。 */
input(name="時間足別スコアを表示（MN1～M5）") bool showTimeFrameScores = true;

/** 通貨強弱ランキングの並び替え基準。 */
input(name="ランキングの並び順") CurrencyStrengthSortType sortType =
    CURRENCY_STRENGTH_SORT_TOTAL;

/** パネルのチャート左端からの距離。単位はピクセル。 */
input(name="表示位置：左から（px）") int panelXDistance = 12;

/** パネルのチャート上端からの距離。単位はピクセル。 */
input(name="表示位置：上から（px）") int panelYDistance = 32;

input group "02. 候補一覧"

/** 通貨強弱順位による売買候補一覧を表示する場合true。 */
input(name="売買候補一覧を表示") bool showEntryCandidates = true;

/** 売買候補一覧の最大表示件数。 */
input(name="候補の最大表示件数") int entryCandidateMaxCount = 10;

input group "03. 計算・更新"

/** オシレーター一致度に応じたスコアの重み付け方式。 */
input(name="スコアの計算方式") CurrencyStrengthVoteWeightMode voteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

/** LIVEのタイマー更新間隔。M5新足でも更新し、TESTERには適用しない。 */
input(name="通常チャートの更新間隔（秒）") int refreshSeconds = 60;

input group "04. DB保存"

/** 通貨強弱の集計結果をデータベースへ保存する場合true。 */
input(name="集計結果をDBに保存") bool databaseEnabled = true;

/** テスターで標準DBへ書き込む場合は明示的に標準を選択する。 */
input(name="テスターDB保存先（LIVEは標準）")
StrengthDatabaseTarget strengthTesterTarget = STRENGTH_DB_VERIFICATION;

/** 保存対象M5足のサーバー年でDBファイルを分割する。 */
const bool databaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;

/** MT5共通フォルダへDBを保存する場合true。TESTERでは必須。 */
input(name="MT5共通フォルダに保存") bool databaseUseCommonFolder = true;

input group "05. DB詳細設定"

/** LIVEで保存済みの同じM5足も更新のたびに再保存する場合true。 */
input(name="同じM5足も再保存（LIVE）") bool databaseSaveEveryRefresh = false;

/** 全28通貨ペアが揃っていない集計結果も保存する場合true。 */
input(name="一部ペアが未取得でも保存") bool databaseSavePartialRuns = false;

/** TESTERのDB保存開始サーバー時刻。0は開始日時を制限しない。 */
input(name="テスター保存開始日時（サーバー時刻）")
datetime databaseSaveStartTime = D'2026.07.16 00:00';

/** LIVEデータの保持日数。0は削除せず、TESTERデータは対象外。 */
input(name="LIVEデータの保持日数（0＝削除なし）") int databaseRetentionDays = 0;

/** このインジケーターの実行状態を所有する。 */
CurrencyStrengthElliotController controller;

/**
 * インジケーターを初期化する。
 *
 * @return 初期化結果。
 */
int OnInit() {
    CurrencyStrengthElliotConfig config;
    config.showRankComparison = showRankComparison;
    config.showRegionRankComparison = showRegionRankComparison;
    config.showTimeFrameScores = showTimeFrameScores;
    config.sortType = sortType;
    config.panelXDistance = panelXDistance;
    config.panelYDistance = panelYDistance;
    config.showEntryCandidates = showEntryCandidates;
    config.entryCandidateMaxCount = entryCandidateMaxCount;
    config.voteWeightMode = voteWeightMode;
    config.refreshSeconds = refreshSeconds;
    config.databaseEnabled = databaseEnabled;
    config.databaseFileName = DatabaseDestination::strength(strengthTesterTarget, Util::isStrategyTester());
    if (config.databaseFileName == "") {
        Print("ERROR CurrencyStrengthElliot invalid database target. Pilot and Build require the tester.");

        return INIT_PARAMETERS_INCORRECT;
    }

    config.databaseSplitByYear = databaseSplitByYear;
    config.databaseUseCommonFolder = databaseUseCommonFolder;
    config.databaseSaveEveryRefresh = databaseSaveEveryRefresh;
    config.databaseSavePartialRuns = databaseSavePartialRuns;
    config.databaseSaveStartTime = databaseSaveStartTime;
    config.databaseRetentionDays = databaseRetentionDays;

    return controller.initialize(config);
}

/**
 * タイマーと保持リソースを解放する。
 *
 * @param reason 終了理由。
 */
void OnDeinit(const int reason) {
    controller.shutdown(reason);
}

/**
 * タイマーごとに通貨強弱を更新する。
 */
void OnTimer() {
    controller.onTimer();
}

/**
 * 日足値幅一覧・スコア開閉とソート・地域・通貨名・候補ペア・各表示条件のクリックを処理する。
 *
 * @param fromEventId チャートイベントID。
 * @param fromLongValue 整数イベント引数。
 * @param fromDoubleValue 実数イベント引数。
 * @param fromStringValue クリックしたチャートオブジェクト名。
 */
void OnChartEvent(
    const int fromEventId,
    const long &fromLongValue,
    const double &fromDoubleValue,
    const string &fromStringValue
) {
    controller.onChartEvent(fromEventId, fromLongValue, fromDoubleValue, fromStringValue);
}

/**
 * テスターでは新しいM5足ごとに通貨強弱を集計する。
 *
 * @return 計算済み本数。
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
    return controller.calculate(ratesTotal);
}
