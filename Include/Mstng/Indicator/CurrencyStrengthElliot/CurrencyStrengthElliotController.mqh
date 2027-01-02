//+------------------------------------------------------------------+
//|                             CurrencyStrengthElliotController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTROLLER_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTROLLER_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotChartEvents.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotDatabase.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotHistory.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotLive.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotPanels.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotSettings.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotSnapshot.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotTester.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotTiming.mqh>
#include <Mstng\Strength\CurrencyStrengthVersion.mqh>

/**
 * 初期化、MT5イベントの振り分けと終了処理。
 */
class CurrencyStrengthElliotController {
public:
    /**
     * 初期状態を設定する。
     */
    CurrencyStrengthElliotController() {
        this.history.bind(this.state, this.panels);
        this.settings.bind(this.state);
        this.panels.bind(this.state);
        this.live.bind(this.state, this.history, this.panels, this.snapshot, this.timing);
        this.timing.bind(this.state);
        this.tester.bind(this.state, this.snapshot);
        this.snapshot.bind(this.state, this.database, this.panels, this.timing);
        this.database.bind(this.state);
        this.events.bind(this.state, this.history, this.panels, this.settings);
    }

    /**
     * タイマーを通常チャートの実行担当へ渡す。
     */
    void onTimer() {
        this.live.onTimer();
    }

    /**
     * パネル操作と履歴イベントを処理する。
     */
    void onChartEvent(const int fromEventId, const long &fromLongValue,
            const double &fromDoubleValue, const string &fromStringValue) {
        this.events.onChartEvent(fromEventId, fromLongValue, fromDoubleValue, fromStringValue);
    }

    /**
     * インジケーターを初期化する。
     *
     * @return 初期化結果。
     */
    int initialize(const CurrencyStrengthElliotConfig &fromConfig) {
        state.config = fromConfig;
        DrawChartRedrawBatch redrawBatch;
        bool isTester = Util::isStrategyTester();

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            Print("CurrencyStrengthElliot does not support optimization");

            return INIT_FAILED;
        }

        if (isTester && _Period != PERIOD_M5) {
            Print("CurrencyStrengthElliot requires M5 in Strategy Tester");

            return INIT_PARAMETERS_INCORRECT;
        }

        if (state.config.refreshSeconds < 1
                || state.config.databaseRetentionDays < 0
                || !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(
                    state.config.voteWeightMode
                )
                || (state.config.showEntryCandidates
                    && (state.config.entryCandidateMaxCount < 1 || state.config.entryCandidateMaxCount > 28))) {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (state.config.databaseEnabled && state.config.databaseFileName == "") {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (isTester && state.config.databaseEnabled && !state.config.databaseUseCommonFolder) {
            Print("CurrencyStrengthElliot requires Common database folder in Strategy Tester");

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!SetIndexBuffer(0, this.hiddenBuffer, INDICATOR_DATA)) {
            return INIT_FAILED;
        }

        string voteWeightModeText =
            CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                state.config.voteWeightMode
            );
        IndicatorSetString(
            INDICATOR_SHORTNAME,
            "Elliot Currency Strength " + voteWeightModeText
        );

        MarketContext context(_Symbol, PERIOD_M15);
        state.logger.setLevel(LOG_INFO);
        state.logger.setMarketContext(context);

        int nextPanelXDistance = state.config.panelXDistance;
        int contentYDistance = state.config.panelYDistance + snapshotHeaderOffset;
        if (state.config.showRankComparison && state.config.showRegionRankComparison) {
            state.drawRegionRankComparison = new DrawCurrencyStrengthRegionRankComparison(
                0,
                nextPanelXDistance,
                contentYDistance,
                voteWeightModeText
            );
            if (state.drawRegionRankComparison != NULL) {
                nextPanelXDistance += state.drawRegionRankComparison.getPanelWidth()
                    + panelGap;
            }
        }

        if (state.config.showRankComparison) {
            state.drawRankComparison = new DrawCurrencyStrengthRankComparison(
                0,
                nextPanelXDistance,
                contentYDistance,
                voteWeightModeText
            );
            if (state.drawRankComparison != NULL) {
                nextPanelXDistance += state.drawRankComparison.getPanelWidth()
                    + panelGap;
            }
        }

        if (state.config.showEntryCandidates) {
            state.drawEntryCandidateList =
                new DrawCurrencyStrengthEntryCandidateList(
                    0,
                    nextPanelXDistance,
                    contentYDistance,
                    state.config.entryCandidateMaxCount,
                    voteWeightModeText
                );
            if (state.drawEntryCandidateList != NULL) {
                nextPanelXDistance += state.drawEntryCandidateList.getPanelWidth()
                    + panelGap;
            }

            state.entryCandidateList =
                new CurrencyStrengthEntryCandidateList();
            state.h1EmaProvider = new CurrencyStrengthH1EmaProvider();
        }

        nextPanelXDistance = MathMax(nextPanelXDistance, state.config.panelXDistance + snapshotHeaderWidth + panelGap);
        state.drawList = new DrawCurrencyStrengthList(
            0,
            nextPanelXDistance,
            state.config.panelYDistance,
            state.config.sortType,
            voteWeightModeText,
            state.config.showTimeFrameScores
        );
        state.scorePanelOffset = nextPanelXDistance - state.config.panelXDistance;
        state.scoreSnapshotReady = false;
        state.scoreOrphanCleanupPending = true;
        settings.loadScoreDisplaySettings();
        settings.loadScoreSortSettings();
        if (state.drawList != NULL) {
            state.drawDailyRangeList = new DrawCurrencyStrengthDailyRangeList(
                0,
                nextPanelXDistance,
                state.config.panelYDistance + state.drawList.getPanelHeight() + stackedPanelGap,
                voteWeightModeText
            );
            state.dailyRangeList = new CurrencyStrengthDailyRangeList();
            settings.loadDailyRangeDisplaySettings();
            if (state.drawDailyRangeList != NULL) {
                state.drawEconomicCalendarSchedule = new DrawEconomicCalendarSchedule(
                    0,
                    nextPanelXDistance + state.drawDailyRangeList.getPanelWidth() + panelGap,
                    state.config.panelYDistance + state.drawList.getPanelHeight() + stackedPanelGap,
                    voteWeightModeText
                );
                state.economicCalendarSchedule = new EconomicCalendarSchedule();
                settings.loadEconomicCalendarDisplaySettings();
            }
        }

        state.oscillatorHandleManager = new OscillatorHandleManager(PERIOD_M15);
        state.calculator = new CurrencyStrengthCalculator(
            state.config.voteWeightMode
        );

        if (state.drawList != NULL) {
            state.drawSnapshotHeader = new DrawCurrencyStrengthSnapshotHeader(
                0,
                state.config.panelXDistance,
                state.config.panelYDistance,
                panels.getSnapshotHeaderWidth(),
                voteWeightModeText
            );
        }

        if (state.drawList == NULL
                || state.drawDailyRangeList == NULL
                || state.dailyRangeList == NULL
                || state.drawEconomicCalendarSchedule == NULL
                || state.economicCalendarSchedule == NULL
                || state.drawSnapshotHeader == NULL
                || (state.config.showRankComparison && state.drawRankComparison == NULL)
                || (state.config.showRankComparison && state.config.showRegionRankComparison
                    && state.drawRegionRankComparison == NULL)
                || state.oscillatorHandleManager == NULL
                || state.calculator == NULL
                || (state.config.showEntryCandidates
                    && (state.drawEntryCandidateList == NULL
                        || state.entryCandidateList == NULL
                        || state.h1EmaProvider == NULL))) {
            releaseResources();

            return INIT_FAILED;
        }

        state.readyHighlightRequested = state.config.showRankComparison && state.config.showEntryCandidates;
        settings.loadEntryDisplaySettings();
        state.firstTargetM5BarTime = 0;
        state.lastLiveAttemptM5BarTime = 0;
        state.lastTesterAttemptM5BarTime = 0;
        state.lastProcessedM5BarTime = 0;
        state.pendingTesterM5BarTime = 0;
        state.testerWarmUpPreparedAt = 0;
        database.resetSaveTimes();
        state.testerWarmUpAttemptCount = 0;
        state.lastTesterHistoryWarmUpProgress = -1;
        state.testerRetryWaitCount = 0;
        state.testerPersistedSnapshotCount = 0;
        state.lastRetryPreparationFailureReason = "";

        state.logger.info(__FUNCTION__, "CurrencyStrengthElliot v" + CURRENCY_STRENGTH_ELLIOT_VERSION);
        timing.resetLiveTiming();

        if (isTester) {
            state.logger.info(
                __FUNCTION__,
                StringFormat(
                    "tester database save window initialized. from=%s",
                    tester.getOptionalTimeText(state.config.databaseSaveStartTime, "TEST_START")
                )
            );
        }

        if (state.config.databaseEnabled && !database.initializeDatabase()) {
            state.logger.error(__FUNCTION__, "currency strength database initialization failed");
            database.releaseDatabaseResources();

            if (isTester) {
                releaseResources();

                return INIT_FAILED;
            }
        }

        if (!isTester || MQLInfoInteger(MQL_VISUAL_MODE)) {
            panels.drawScorePanel();
            if (!state.drawSnapshotHeader.draw(
                0,
                0,
                state.calculator.getExpectedPairCount()
            )) {
                state.logger.error(__FUNCTION__, "currency strength snapshot header draw failed");
                state.drawSnapshotHeader.clear();
            }
        }

        if (!isTester) {
            state.nextRegularTimerTick = GetTickCount64() + (ulong)state.config.refreshSeconds * 1000;
            if (!EventSetTimer(state.config.refreshSeconds)) {
                state.logger.error(__FUNCTION__, "EventSetTimer failed");
                releaseResources();

                return INIT_FAILED;
            }

            state.liveTimerSeconds = state.config.refreshSeconds;
            live.processLiveSnapshot(true, "INIT");
            redrawBatch.finish();
            panels.drawDailyRangePanel(true);
        }

        return INIT_SUCCEEDED;
    }

    /**
     * タイマーと保持リソースを解放する。
     *
     * @param reason 終了理由。
     */
    void shutdown(const int reason) {
        DrawChartRedrawBatch redrawBatch;
        EventKillTimer();

        if (Util::isStrategyTester()) {
            tester.logTesterSnapshotSummary();
        }

        releaseResources();
    }

    /**
     * テスターでは新しいM5足ごとに通貨強弱を集計する。
     *
     * @return 計算済み本数。
     */
    int calculate(const int ratesTotal) {
        if (!Util::isStrategyTester()) {
            live.processLiveSnapshot(false);
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.refreshNewMarkers();
            }

            return ratesTotal;
        }

        tester.processTesterSnapshots();
        if (state.drawEntryCandidateList != NULL) {
            state.drawEntryCandidateList.refreshNewMarkers();
        }

        return ratesTotal;
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext state;

    /** 集計結果の保存条件、年別DBと保持期限の管理。 */
    CurrencyStrengthElliotDatabase database;

    /** チャート操作とパネルの連携。 */
    CurrencyStrengthElliotChartEvents events;

    /** 履歴の選択と前後移動。 */
    CurrencyStrengthElliotHistory history;

    /** 通常チャートの更新、タイマーと再試行。 */
    CurrencyStrengthElliotLive live;

    /** 各パネルの配置、描画と選択の同期。 */
    CurrencyStrengthElliotPanels panels;

    /** 表示設定の保存と復元。 */
    CurrencyStrengthElliotSettings settings;

    /** 確定票の準備、集計と候補パネルへの反映。 */
    CurrencyStrengthElliotSnapshot snapshot;

    /** テスターの履歴準備、M5ごとの集計と再試行。 */
    CurrencyStrengthElliotTester tester;

    /** 通常チャートの処理時間の記録と表示。 */
    CurrencyStrengthElliotTiming timing;

    /** MT5の非表示プロット用バッファ。 */
    double hiddenBuffer[];

    /**
     * 保持している描画、集計およびハンドル管理クラスを解放する。
     */
    void releaseResources() {
        database.releaseDatabaseResources();
        timing.resetLiveTiming();

        state.firstTargetM5BarTime = 0;
        state.lastLiveAttemptM5BarTime = 0;
        state.pendingH1M5BarTime = 0;
        state.readyH1PairCount = -1;
        state.displayedCompleteM5BarTime = 0;
        state.lastLiveAttemptTick = 0;
        state.nextRegularTimerTick = 0;
        state.liveTimerSeconds = 0;
        state.lastTesterAttemptM5BarTime = 0;
        state.lastProcessedM5BarTime = 0;
        state.pendingTesterM5BarTime = 0;
        state.testerWarmUpPreparedAt = 0;
        state.testerWarmUpAttemptCount = 0;
        state.lastTesterHistoryWarmUpProgress = -1;
        state.testerRetryWaitCount = 0;
        state.testerPersistedSnapshotCount = 0;
        state.lastRetryPreparationFailureReason = "";

        if (state.drawSnapshotHeader != NULL) {
            state.drawSnapshotHeader.clear();
            delete state.drawSnapshotHeader;
            state.drawSnapshotHeader = NULL;
        }

        if (state.drawRegionRankComparison != NULL) {
            state.drawRegionRankComparison.clear();
            delete state.drawRegionRankComparison;
            state.drawRegionRankComparison = NULL;
        }

        if (state.drawRankComparison != NULL) {
            state.drawRankComparison.clear();
            delete state.drawRankComparison;
            state.drawRankComparison = NULL;
        }

        if (state.drawEntryCandidateList != NULL) {
            state.drawEntryCandidateList.clear();
            delete state.drawEntryCandidateList;
            state.drawEntryCandidateList = NULL;
        }

        if (state.drawList != NULL) {
            state.drawList.clear();
            delete state.drawList;
            state.drawList = NULL;
        }

        if (state.drawDailyRangeList != NULL) {
            state.drawDailyRangeList.clear();
            delete state.drawDailyRangeList;
            state.drawDailyRangeList = NULL;
        }

        if (state.drawEconomicCalendarSchedule != NULL) {
            delete state.drawEconomicCalendarSchedule;
            state.drawEconomicCalendarSchedule = NULL;
        }

        if (state.economicCalendarSchedule != NULL) {
            delete state.economicCalendarSchedule;
            state.economicCalendarSchedule = NULL;
        }

        if (state.dailyRangeList != NULL) {
            delete state.dailyRangeList;
            state.dailyRangeList = NULL;
        }

        if (state.trendContinuationProvider != NULL) {
            delete state.trendContinuationProvider;
            state.trendContinuationProvider = NULL;
        }

        state.entryCandidateM5BarTime = 0;
        if (state.entryCandidateList != NULL) {
            delete state.entryCandidateList;
            state.entryCandidateList = NULL;
        }

        if (state.h1EmaProvider != NULL) {
            delete state.h1EmaProvider;
            state.h1EmaProvider = NULL;
        }

        state.entryEmaRetryTick = 0;
        state.entryCandidateSnapshotReady = false;
        state.scoreSnapshotReady = false;
        state.scorePanelOffset = 0;
        state.scoreOrphanCleanupPending = true;
        state.readyHighlightRequested = false;

        if (state.calculator != NULL) {
            delete state.calculator;
            state.calculator = NULL;
        }

        if (state.oscillatorHandleManager != NULL) {
            delete state.oscillatorHandleManager;
            state.oscillatorHandleManager = NULL;
        }
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_CONTROLLER_MQH
