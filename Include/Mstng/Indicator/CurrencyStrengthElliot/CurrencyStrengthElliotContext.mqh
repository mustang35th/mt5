//+------------------------------------------------------------------+
//|                                CurrencyStrengthElliotContext.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTEXT_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTEXT_MQH

#include <Mstng\Calendar\EconomicCalendarSchedule.mqh>
#include <Mstng\Common\HistoryWarmUpResult.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Service\CurrencyStrengthYearlyPersistenceService.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Info\DrawEconomicCalendarSchedule.mqh>
#include <Mstng\Draw\Strength\Comparison\DrawCurrencyStrengthRankComparison.mqh>
#include <Mstng\Draw\Strength\Comparison\DrawCurrencyStrengthRegionRankComparison.mqh>
#include <Mstng\Draw\Strength\CurrencyStrengthDisplaySettings.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthDailyRangeList.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthEntryCandidateList.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthList.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthSnapshotHeader.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculator.mqh>
#include <Mstng\Strength\CurrencyStrengthSortType.mqh>
#include <Mstng\Strength\Ema\CurrencyStrengthH1EmaProvider.mqh>
#include <Mstng\Strength\Entry\CurrencyStrengthEntryCandidateList.mqh>
#include <Mstng\Strength\Range\CurrencyStrengthDailyRangeList.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankHistoryNavigation.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankHistorySelection.mqh>
#include <Mstng\Strength\Trend\CurrencyStrengthTrendContinuationProvider.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/**
 * 通貨強弱集計の実行結果。
 */
enum CurrencyStrengthExecutionStatus {
    currencyStrengthExecutionSucceeded = 0,
    currencyStrengthExecutionNotReady = 1,
    currencyStrengthExecutionFailed = 2
};

/** LIVEで未取得の確定H1票を再確認する間隔（秒）。 */
const int liveH1RetrySeconds = 2;

/** テスター診断ログを約1日ごとに出力するM5足数。 */
const int testerDiagnosticLogIntervalBars = 288;

/** ZigZagElliotと揃えるMN1履歴のウォームアップ必要本数。 */
const int testerMonthlyHistoryWarmUpBars = 61;

/** ZigZagElliotと揃えるW1以下履歴のウォームアップ必要本数。 */
const int testerStandardHistoryWarmUpBars = 206;

/** 隣接する表示パネル間の間隔。 */
const int panelGap = 12;

/** 共通日時欄24pxとパネル上側の余白4px。 */
const int snapshotHeaderOffset = 28;

/** JST・SRVの秒付き日時が収まる共通日時欄の幅。 */
const int snapshotHeaderWidth = 500;

/** 上段スコアと、その直下の日足値幅の間隔。 */
const int stackedPanelGap = 4;

/**
 * イベント間で共有する状態とリソース。
 */
class CurrencyStrengthElliotContext {
public:
    /** MT5から受け取った入力設定。 */
    CurrencyStrengthElliotConfig config;

    /** ログ。 */
    Logger logger;

    /** 出力候補一覧。 */
    DrawCurrencyStrengthEntryCandidateList *drawEntryCandidateList;

    /** 通貨別スコア一覧。 */
    DrawCurrencyStrengthList *drawList;

    /** 順位比較。 */
    DrawCurrencyStrengthRankComparison *drawRankComparison;

    /** 地域順位比較。 */
    DrawCurrencyStrengthRegionRankComparison *drawRegionRankComparison;

    /** 集計時刻ヘッダー。 */
    DrawCurrencyStrengthSnapshotHeader *drawSnapshotHeader;

    /** 日足の元値幅・円換算値幅を表示する右端パネル。 */
    DrawCurrencyStrengthDailyRangeList *drawDailyRangeList;

    /** 日足値幅一覧専用の取得結果。通貨強弱判定・DB保存とは独立する。 */
    CurrencyStrengthDailyRangeList *dailyRangeList;

    /** 日足値幅の右隣に経済指標の予定を表示する。 */
    DrawEconomicCalendarSchedule *drawEconomicCalendarSchedule;

    /** 経済指標の取得結果。通貨強弱集計とは独立して5分間保持する。 */
    EconomicCalendarSchedule *economicCalendarSchedule;

    /** オシレーターハンドル管理。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /** 通貨強弱の集計。 */
    CurrencyStrengthCalculator *calculator;

    /** 売買候補一覧。 */
    CurrencyStrengthEntryCandidateList *entryCandidateList;

    /** 確定足EMAの取得。 */
    CurrencyStrengthH1EmaProvider *h1EmaProvider;

    /** 継続モードで必要になったときだけ生成する履歴取得担当。 */
    CurrencyStrengthTrendContinuationProvider *trendContinuationProvider;

    /** 最新候補を構築したM5集計時刻。0は候補未準備。 */
    datetime entryCandidateM5BarTime;

    /** H4・H1の確定足EMAを再取得する時刻。0は再取得不要。 */
    ulong entryEmaRetryTick;

    /** 候補の集計結果を表示できる場合true。 */
    bool entryCandidateSnapshotReady;

    /** スコア再展開に利用できる集計結果を保持している場合true。 */
    bool scoreSnapshotReady;

    /** 全パネル左端からスコアパネルまでの固定距離。 */
    int scorePanelOffset;

    /** 初期化後に、保存チャート由来の旧スコア・日足値幅描画を一度確認する。 */
    bool scoreOrphanCleanupPending;

    /** 候補強調のユーザー設定。一時的な集計・描画失敗では解除しない。 */
    bool readyHighlightRequested;

    /** 初回の集計対象足。 */
    datetime firstTargetM5BarTime;

    /** 通常チャートの前回試行足。 */
    datetime lastLiveAttemptM5BarTime;

    /** LIVE集計と独立した直近の保存状況。 */
    string liveSaveStatus;

    /** 現在足で一度でも保存済みの場合true。再集計失敗と未保存を区別する。 */
    bool liveBarSaved;

    /** 同じM5足内での追加再試行予定。0は予約なし。 */
    ulong liveSaveRetryTick;

    /** 現在足で予約した追加再試行の回数。 */
    int liveSaveRetryCount;

    /** テスターの前回試行足。 */
    datetime lastTesterAttemptM5BarTime;

    /** 処理済みの最終M5足。 */
    datetime lastProcessedM5BarTime;

    /** テスターで再試行中のM5足。 */
    datetime pendingTesterM5BarTime;

    /** 履歴準備完了時刻。 */
    datetime testerWarmUpPreparedAt;

    /** 履歴準備の試行回数。 */
    int testerWarmUpAttemptCount;

    /** 直近の履歴準備進捗率。 */
    int lastTesterHistoryWarmUpProgress;

    /** テスターの再試行待機回数。 */
    int testerRetryWaitCount;

    /** テスターの保存件数。 */
    int testerPersistedSnapshotCount;

    /** 前回の準備失敗理由。 */
    string lastRetryPreparationFailureReason;

    /** 28ペアのH1票を待っているM5対象時刻。 */
    datetime pendingH1M5BarTime;

    /** 前回ヘッダーに表示した確認済みH1ペア数。 */
    int readyH1PairCount;

    /** 現在表示中の完全な順位に対応するM5時刻。 */
    datetime displayedCompleteM5BarTime;

    /** LIVEで直近に集計を試みた単調増加ミリ秒。 */
    ulong lastLiveAttemptTick;

    /** 通常の集計と日足・カレンダーなどを次回更新する単調増加ミリ秒。 */
    ulong nextRegularTimerTick;

    /** 現在登録されているLIVEタイマーの周期。 */
    int liveTimerSeconds;

    /**
     * 初期状態を設定する。
     */
    CurrencyStrengthElliotContext() {
        this.drawEntryCandidateList = NULL;
        this.drawList = NULL;
        this.drawRankComparison = NULL;
        this.drawRegionRankComparison = NULL;
        this.drawSnapshotHeader = NULL;
        this.drawDailyRangeList = NULL;
        this.dailyRangeList = NULL;
        this.drawEconomicCalendarSchedule = NULL;
        this.economicCalendarSchedule = NULL;
        this.oscillatorHandleManager = NULL;
        this.calculator = NULL;
        this.entryCandidateList = NULL;
        this.h1EmaProvider = NULL;
        this.trendContinuationProvider = NULL;
        this.entryCandidateM5BarTime = 0;
        this.entryEmaRetryTick = 0;
        this.entryCandidateSnapshotReady = false;
        this.scoreSnapshotReady = false;
        this.scorePanelOffset = 0;
        this.scoreOrphanCleanupPending = true;
        this.readyHighlightRequested = false;
        this.firstTargetM5BarTime = 0;
        this.lastLiveAttemptM5BarTime = 0;
        this.lastTesterAttemptM5BarTime = 0;
        this.lastProcessedM5BarTime = 0;
        this.pendingTesterM5BarTime = 0;
        this.testerWarmUpPreparedAt = 0;
        this.testerWarmUpAttemptCount = 0;
        this.lastTesterHistoryWarmUpProgress = 0;
        this.testerRetryWaitCount = 0;
        this.testerPersistedSnapshotCount = 0;
        this.lastRetryPreparationFailureReason = "";
        this.pendingH1M5BarTime = 0;
        this.readyH1PairCount = -1;
        this.displayedCompleteM5BarTime = 0;
        this.lastLiveAttemptTick = 0;
        this.nextRegularTimerTick = 0;
        this.liveTimerSeconds = 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTEXT_MQH
