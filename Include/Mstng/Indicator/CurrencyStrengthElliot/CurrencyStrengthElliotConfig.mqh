//+------------------------------------------------------------------+
//|                                 CurrencyStrengthElliotConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_CONFIG_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_CONFIG_MQH

#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthSortType.mqh>

/**
 * 起動時に確定する入力設定。
 */
struct CurrencyStrengthElliotConfig {
    /** 長中期と中短期の順位を接続する比較パネルを表示する場合true。 */
    bool showRankComparison;

    /** 通貨順位比較の左に、地域の平均順位比較も表示する場合true。 */
    bool showRegionRankComparison;

    /** MN1からM5までの時間足別スコア列を表示する場合true。 */
    bool showTimeFrameScores;

    /** 通貨強弱ランキングの並び替え基準。 */
    CurrencyStrengthSortType sortType;

    /** パネルのチャート左端からの距離。単位はピクセル。 */
    int panelXDistance;

    /** パネルのチャート上端からの距離。単位はピクセル。 */
    int panelYDistance;

    /** 通貨強弱順位による売買候補一覧を表示する場合true。 */
    bool showEntryCandidates;

    /** 売買候補一覧の最大表示件数。 */
    int entryCandidateMaxCount;

    /** オシレーター一致度に応じたスコアの重み付け方式。 */
    CurrencyStrengthVoteWeightMode voteWeightMode;

    /** LIVEのタイマー更新間隔。M5新足でも更新し、TESTERには適用しない。 */
    int refreshSeconds;

    /** 通貨強弱の集計結果をデータベースへ保存する場合true。 */
    bool databaseEnabled;

    /** 年別分割時の年付与前のデータベースファイル名。 */
    string databaseFileName;

    /** 保存対象M5足のサーバー時刻の年ごとにDBファイルを分ける場合true。 */
    bool databaseSplitByYear;

    /** MT5共通フォルダへDBを保存する場合true。TESTERでは必須。 */
    bool databaseUseCommonFolder;

    /** LIVEで保存済みの同じM5足も更新のたびに再保存する場合true。 */
    bool databaseSaveEveryRefresh;

    /** 全28通貨ペアが揃っていない集計結果も保存する場合true。 */
    bool databaseSavePartialRuns;

    /** TESTERのDB保存開始サーバー時刻。0は開始日時を制限しない。 */
    datetime databaseSaveStartTime;

    /** LIVEデータの保持日数。0は削除せず、TESTERデータは対象外。 */
    int databaseRetentionDays;
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_CONFIG_MQH
