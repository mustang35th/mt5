//+------------------------------------------------------------------+
//|                        CurrencyStrengthRankHistoryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_MQH

#include <Mstng\Draw\Chart\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthRankAndRibbon.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankBuffers.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankHistoryProvider.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankLabels.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankTiming.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthRankHistoryControllerBase.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthVersion.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨ペア順位履歴の初期化とイベントごとの取得・表示を制御する。
 */
class CurrencyStrengthRankHistoryController : public CurrencyStrengthRankHistoryControllerBase {
public:
    /**
     * 初回取得前と初期化失敗時の状態を設定する。
     */
    CurrencyStrengthRankHistoryController() {
        this.rankAndRibbonOwnerReady = false;
        this.rankAndRibbonOwner = false;
        this.lastDisplayStartM5BarTime = 0;
        this.lastCalculatedBarTime = 0;
    }

    /**
     * インジケータを初期化する。
     *
     * @return 初期化結果。
     */
    int initialize(
        const CurrencyStrengthRankPeriod fromRankPeriod,
        const int fromHistoryDays,
        const int fromSubPanelHeight,
        const bool fromRankAndRibbonVisible,
        const CurrencyStrengthRankDatabaseProfile fromDatabaseProfile,
        const CurrencyStrengthVoteWeightMode fromVoteWeightMode,
        const string fromDatabaseFileName,
        const bool fromDatabaseSplitByYear,
        const bool fromDatabaseUseCommonFolder
    ) {
        context.periodMode = fromRankPeriod;
        context.displayDays = fromHistoryDays;
        context.panelHeight = fromSubPanelHeight;
        context.showRibbon = fromRankAndRibbonVisible;
        context.profile = fromDatabaseProfile;
        context.weightMode = fromVoteWeightMode;
        context.fileName = fromDatabaseFileName;
        context.splitByYear = fromDatabaseSplitByYear;
        context.useCommonFolder = fromDatabaseUseCommonFolder;

        provider.bind(GetPointer(context));
        buffers.bind(GetPointer(context), GetPointer(provider));
        labels.bind(GetPointer(context), GetPointer(provider), GetPointer(buffers));

        bool isTester = Util::isStrategyTester();

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            Print("CurrencyStrengthRankHistory does not support optimization");

            return INIT_FAILED;
        }

        if (context.displayDays < 1
                || context.displayDays > 366
                || context.panelHeight < 0
                || !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(
                    context.weightMode
                )) {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (context.fileName == "") {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (isTester && !context.useCommonFolder) {
            Print(
                "CurrencyStrengthRankHistory requires Common database folder "
                + "in Strategy Tester"
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (!buffers.initializeBuffers()) {
            return INIT_FAILED;
        }

        if (context.panelHeight > 0
                && !IndicatorSetInteger(INDICATOR_HEIGHT, context.panelHeight)) {
            return INIT_FAILED;
        }

        context.logger.setLevel(LOG_INFO);
        context.m5Seconds = PeriodSeconds(PERIOD_M5);

        if (context.m5Seconds <= 0) {
            context.logger.error(__FUNCTION__, "M5 period seconds resolution failed");

            return INIT_FAILED;
        }

        CurrencyStrengthPairInfo pair;
        pair.load(_Symbol);
        context.baseCurrency = pair.baseCurrency;
        context.quoteCurrency = pair.quoteCurrency;

        if (!pair.hasBoth()) {
            context.logger.error(
                __FUNCTION__,
                StringFormat(
                    "symbol currency resolution failed. symbol=%s base=%s quote=%s",
                    _Symbol,
                    context.baseCurrency,
                    context.quoteCurrency
                )
            );

            return INIT_FAILED;
        }

        bool useTesterProfile = context.usesTesterDatabaseProfile(isTester);
        provider.calculationVersion =
            CurrencyStrengthCalculationProfile::getCalculationVersion(
                useTesterProfile,
                context.weightMode
            );
        if (context.usesLiveThenTesterDatabaseProfile()) {
            context.sourceMode = "LIVE>TESTER";
        } else {
            context.sourceMode = CurrencyStrengthCalculationProfile::getSourceMode(
                useTesterProfile
            );
        }
        buffers.configurePlots();

        if (!provider.initializeDatabase()) {
            return INIT_FAILED;
        }

        string drawObjectSuffix = StringFormat(
            "%d_%I64u",
            (int)context.periodMode,
            GetTickCount64()
        );
        if (!labels.createLabels(drawObjectSuffix, isTester)) {
            labels.releaseLabels();
            provider.releaseDatabase();

            return INIT_FAILED;
        }

        if (context.showRibbon) {
            context.rankAndRibbonDraw = new DrawCurrencyStrengthRankAndRibbon(
                ChartID(),
                drawObjectSuffix,
                GetPointer(context.chartRedrawRequest)
            );

            if (context.rankAndRibbonDraw == NULL) {
                return INIT_FAILED;
            }
        }

        if (!isTester && !EventSetTimer(displayCheckSeconds)) {
            context.logger.error(__FUNCTION__, "rank history timer initialization failed");

            return INIT_FAILED;
        }

        ArrayResize(provider.rankPoints, 0);
        provider.rankPointStartIndex = 0;
        provider.rankPointDisplayStartM5BarTime = 0;
        provider.lastQueryTargetM5BarTime = 0;
        this.lastDisplayStartM5BarTime = 0;
        provider.lastQueryTickCount = 0;
        provider.rankPointCacheReady = false;
        provider.rankDataVersion = 0;
        labels.rankPeriodLabelReady = false;
        labels.rankReloadButtonReady = false;
        labels.rankReloadTooltip = labels.getRankReloadDescription();
        labels.rankReloadColor = clrSilver;
        context.rankRibbonTooltipDirty = false;
        labels.rankLabelObjectsPrepared = false;
        this.rankAndRibbonOwnerReady = false;
        this.rankAndRibbonOwner = false;
        this.lastCalculatedBarTime = 0;
        labels.latestRankBarTime = 0;
        labels.latestBaseRank = 0;
        labels.latestQuoteRank = 0;
        labels.latestRankSourceMode = "";
        provider.resetRankQueryDisplayStatus();
        labels.latestRankLabelsDirty = false;
        labels.latestRankPositionKey = "";
        labels.cachedBaseLabelTime = 0;
        labels.cachedQuoteLabelTime = 0;

        if (!isTester && context.showRibbon
                && !this.rankRibbonMouseMoveSubscription.acquire(ChartID())) {
            // 帯のマウス説明を準備できなくても順位表示を開始し、タイマーで再試行する。
            context.logger.error(__FUNCTION__, "rank ribbon mouse events unavailable; retrying from timer");
        }

        if (!isTester) {
            timing.reset();
        }

        context.logger.info(__FUNCTION__, "pairRank v" + CURRENCY_STRENGTH_RANK_HISTORY_VERSION
            + " " + context.getRankPeriodLabel());

        return INIT_SUCCEEDED;
    }

    /**
     * インジケータで使用したリソースを解放する。
     */
    void shutdown() {
        timing.report(context.logger, context.getRankPeriodLabel(), true);
        this.rankRibbonMouseMoveSubscription.release();
        context.rankRibbonTooltipDirty = false;
        EventKillTimer();

        if (labels.rankReloadButtonDraw != NULL) {
            delete labels.rankReloadButtonDraw;
            labels.rankReloadButtonDraw = NULL;
        }

        labels.rankReloadButtonReady = false;
        provider.resetRankQueryDisplayStatus();

        if (context.rankAndRibbonDraw != NULL) {
            delete context.rankAndRibbonDraw;
            context.rankAndRibbonDraw = NULL;
        }

        labels.releaseLabels();
        provider.releaseDatabase();

        ArrayFree(provider.rankPoints);
        provider.rankPointStartIndex = 0;
        provider.rankPointDisplayStartM5BarTime = 0;
        context.m5Seconds = 0;
        provider.calculationVersion = "";
        context.sourceMode = "";
        provider.rankPointCacheReady = false;
        provider.rankDataVersion = 0;
        labels.rankPeriodLabelReady = false;
        labels.rankLabelObjectsPrepared = false;
        this.rankAndRibbonOwnerReady = false;
        this.rankAndRibbonOwner = false;
        labels.latestRankLabelsDirty = false;
        labels.latestRankPositionKey = "";
        labels.cachedBaseLabelTime = 0;
        labels.cachedQuoteLabelTime = 0;
        context.chartRedrawRequest.flush(ChartID());
    }

    /**
     * DBの順位履歴をチャート時間へ割り当てる。
     *
     * @return 計算済みバー数。
     */
    int calculate(const int ratesTotal, const int previousCalculated, const datetime &time[]) {
        if (!labels.rankLabelObjectsPrepared) {
            labels.rankLabelObjectsPrepared = labels.clearStaleRankLabelObjects();
        }

        if (!labels.rankLabelObjectsPrepared) {
            context.chartRedrawRequest.flush(ChartID());

            return previousCalculated;
        }

        if (!labels.rankPeriodLabelReady) {
            labels.rankPeriodLabelReady = labels.drawRankPeriodLabel();
        }

        if (!labels.rankReloadButtonReady) {
            labels.rankReloadButtonReady = labels.drawRankReloadButton();
        }

        if (ratesTotal <= 0 || provider.rankQueryService == NULL) {
            context.chartRedrawRequest.flush(ChartID());

            return 0;
        }

        ArraySetAsSeries(time, true);

        datetime targetM5BarTime = context.getTargetM5BarTime(time[0]);

        if (targetM5BarTime <= 0) {
            context.chartRedrawRequest.flush(ChartID());

            return previousCalculated;
        }

        datetime displayStartM5BarTime = context.getDisplayStartM5BarTime(
            targetM5BarTime
        );
        bool isTester = Util::isStrategyTester();
        bool bufferChanged = false;
        bool sourceChanged = false;
        bool ribbonChanged = false;
        datetime changedStartM5BarTime = targetM5BarTime;

        if (provider.shouldRefreshRankPoints(targetM5BarTime, isTester)) {
            ulong historyStarted = GetMicrosecondCount();
            bool loaded = provider.refreshRankPoints(
                displayStartM5BarTime,
                targetM5BarTime,
                changedStartM5BarTime,
                bufferChanged,
                sourceChanged,
                ribbonChanged
            );
            timing.history.record(historyStarted);
            if (!loaded) {
                timing.failures++;
            } else if (provider.findRankPointIndex(targetM5BarTime) < 0) {
                timing.missing++;
            }
        }

        bool fullRefresh = needsFullRefresh(ratesTotal, previousCalculated, displayStartM5BarTime);
        bool updateBuffers = fullRefresh || bufferChanged
            || chartChanged(ratesTotal, previousCalculated, time[0], displayStartM5BarTime);
        if (fullRefresh) {
            labels.latestRankPositionKey = "";
        }

        if (updateBuffers) {
            ulong bufferStarted = GetMicrosecondCount();
            refreshBuffers(buffers, ratesTotal, previousCalculated, time, displayStartM5BarTime,
                targetM5BarTime, fullRefresh, bufferChanged, changedStartM5BarTime);
            timing.buffers.record(bufferStarted);
        }

        ulong displayStarted = GetMicrosecondCount();
        if (updateBuffers) {
            labels.drawLatestRankLabels(ratesTotal, time, displayStartM5BarTime);
        } else if (sourceChanged || provider.rankSourceStatusDirty) {
            labels.drawLatestRankSourceLabel();
        } else if (labels.latestRankLabelsDirty) {
            labels.drawCachedLatestRankLabels();
        }

        if (updateBuffers || ribbonChanged || context.rankRibbonTooltipDirty) {
            drawRankAndRibbon(fullRefresh);
        }

        context.chartRedrawRequest.flush(ChartID());
        timing.display.record(displayStarted);

        return ratesTotal;
    }

    /**
     * 通常チャートで10秒ごとに帯の表示・描画担当を確認し、マウスイベントとラベル描画を再試行する。
     * 画面変更・新足・履歴変更時の更新は各イベントで行う。
     */
    void onTimer() {
        ulong timerStarted = GetMicrosecondCount();
        if (!Util::isStrategyTester() && context.showRibbon) {
            this.rankRibbonMouseMoveSubscription.acquire(ChartID());
        }

        this.rankAndRibbonOwnerReady = false;
        int subWindow = -1;

        if (labels.rankLabelObjectsPrepared) {
            subWindow = ChartWindowFind();
            labels.rankReloadButtonReady = labels.drawRankReloadButton(subWindow);
        }

        if (labels.rankLabelObjectsPrepared && labels.latestRankLabelsDirty) {
            labels.drawCachedLatestRankLabels(subWindow);
        } else if (labels.rankLabelObjectsPrepared && provider.rankSourceStatusDirty) {
            labels.drawLatestRankSourceLabel(subWindow);
        }

        drawRankAndRibbon(false, subWindow);
        context.chartRedrawRequest.flush(ChartID());
        timing.timer.record(timerStarted);
        timing.report(context.logger, context.getRankPeriodLabel(), false);
    }

    /**
     * 帯の詳細表示・再読込ボタンの操作と、チャート変更時のラベル・帯の再配置を処理する。
     *
     * @param fromEventId イベントID。
     * @param fromLongParameter long型イベント値。
     * @param fromDoubleParameter double型イベント値。
     * @param fromStringParameter string型イベント値。
     */
    void onChartEvent(
        const int fromEventId,
        const long &fromLongParameter,
        const double &fromDoubleParameter,
        const string &fromStringParameter
    ) {
        if (fromEventId == CHARTEVENT_MOUSE_MOVE) {
            if (!Util::isStrategyTester() && context.rankAndRibbonDraw != NULL
                    && provider.rankPointCacheReady) {
                context.rankAndRibbonDraw.handleMouseMove(
                    (int)fromLongParameter, (int)fromDoubleParameter, provider.rankPoints,
                    context.baseCurrency, context.quoteCurrency, provider.rankPointStartIndex
                );
            }

            return;
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK
                && labels.rankReloadButtonDraw != NULL
                && labels.rankReloadButtonDraw.handleClick(fromStringParameter)) {
            string failureReason = "";
            bool reloaded = reloadRankHistory(failureReason);
            if (provider.rankSourceStatusDirty) {
                labels.drawLatestRankSourceLabel();
            }

            labels.rankReloadTooltip = labels.getRankReloadDescription();
            if (reloaded) {
                labels.rankReloadColor = clrPaleGreen;
                labels.rankReloadTooltip += "\n前回：再読込成功 SERVER "
                    + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS)
                    + StringFormat(" / %d件", provider.getRankPointCount());
            } else {
                labels.rankReloadColor = clrOrange;
                labels.rankReloadTooltip += "\n前回：再読込失敗（順位表示は維持）\n" + failureReason;
            }

            labels.rankReloadButtonReady = labels.drawRankReloadButton();
            context.chartRedrawRequest.flush(ChartID());

            return;
        }

        if (fromEventId != CHARTEVENT_CHART_CHANGE) {
            return;
        }

        if (context.rankAndRibbonDraw != NULL) {
            context.rankAndRibbonDraw.invalidateViewCache();
        }

        this.rankAndRibbonOwnerReady = false;

        if (!labels.rankLabelObjectsPrepared) {
            labels.rankLabelObjectsPrepared = labels.clearStaleRankLabelObjects();
        }

        if (!labels.rankLabelObjectsPrepared) {
            context.chartRedrawRequest.flush(ChartID());

            return;
        }

        ulong viewportStarted = GetMicrosecondCount();
        int subWindow = ChartWindowFind();
        labels.rankPeriodLabelReady = labels.drawRankPeriodLabel(subWindow);
        labels.rankReloadButtonReady = labels.drawRankReloadButton(subWindow);
        labels.latestRankLabelsDirty = true;
        labels.drawCachedLatestRankLabels(subWindow);
        drawRankAndRibbon(false, subWindow);
        context.chartRedrawRequest.flush(ChartID());
        timing.viewport.record(viewportStarted);
    }

private:
    /** 通貨ペアの順位取得と表示の計測。 */
    CurrencyStrengthPairRankTiming timing;

    /** 設定と共有状態。 */
    CurrencyStrengthPairRankContext context;

    /** 順位履歴。 */
    CurrencyStrengthPairRankHistoryProvider provider;

    /** 順位バッファ。 */
    CurrencyStrengthPairRankBuffers buffers;

    /** 順位表示。 */
    CurrencyStrengthPairRankLabels labels;

    /** 帯詳細用のマウスイベントを同じチャートの利用者間で共有する。 */
    ChartMouseMoveSubscription rankRibbonMouseMoveSubscription;

    /** 通常チャートのAND帯描画担当を確認済みの場合true。 */
    bool rankAndRibbonOwnerReady;

    /** 前回の確認でこのインスタンスがAND帯の描画担当だった場合true。 */
    bool rankAndRibbonOwner;

    /**
     * 表示中の全期間を取得し、ティックを待たず順位線・ラベル・帯へ反映する。
     * 必要なチャート足を先に準備し、DB取得成功まで既存キャッシュと表示を維持する。
     *
     * @param fromFailureReason 再読込できなかった場合の表示用説明。
     * @return 履歴取得と表示バッファの更新が完了した場合true。
     */
    bool reloadRankHistory(string &fromFailureReason) {
        fromFailureReason = "";
        if (Util::isStrategyTester() || provider.rankQueryService == NULL
                || !labels.rankLabelObjectsPrepared || this.lastCalculatedBarTime <= 0
                || context.m5Seconds <= 0) {
            fromFailureReason = "通常チャートの初回表示が完了してから再操作してください。";

            return false;
        }

        int barCount = ArraySize(buffers.baseDisplayRankBuffer);
        if (barCount <= 0
                || ArraySize(buffers.quoteDisplayRankBuffer) != barCount
                || ArraySize(buffers.baseActualRankBuffer) != barCount
                || ArraySize(buffers.quoteActualRankBuffer) != barCount
                || ArraySize(buffers.rankSignalDisplayBuffer) != barCount
                || ArraySize(buffers.rankSignalColorBuffer) != barCount
                || ArraySize(buffers.baseRankFillBuffer) != barCount
                || ArraySize(buffers.quoteRankFillBuffer) != barCount) {
            fromFailureReason = "表示バッファの準備待ちです。少し待って再操作してください。";

            return false;
        }

        datetime barTimes[];
        ArraySetAsSeries(barTimes, true);
        if (CopyTime(_Symbol, _Period, 0, barCount, barTimes) != barCount
                || barTimes[0] != this.lastCalculatedBarTime) {
            fromFailureReason = "チャート足を取得できないか、足の更新待ちです。再操作してください。";

            return false;
        }

        datetime targetM5BarTime = context.getTargetM5BarTime(barTimes[0]);
        if (targetM5BarTime <= 0) {
            fromFailureReason = "再読込の基準時刻を取得できませんでした。";

            return false;
        }

        datetime displayStartM5BarTime = context.getDisplayStartM5BarTime(targetM5BarTime);
        bool bufferChanged = false;
        bool sourceChanged = false;
        bool ribbonChanged = false;
        datetime changedStartM5BarTime = displayStartM5BarTime;

        // 差し替えられたDBファイルも開き直す。順位キャッシュは取得成功まで保持する。
        provider.rankQueryService.close();
        if (!provider.refreshRankPoints(
            displayStartM5BarTime, targetM5BarTime, changedStartM5BarTime,
            bufferChanged, sourceChanged, ribbonChanged, true
        )) {
            fromFailureReason = "DBが見つからないか、履歴の取得・反映に失敗しました。ログを確認してください。";

            return false;
        }

        labels.latestRankPositionKey = "";
        buffers.fillAllBuffers(barCount, barTimes, displayStartM5BarTime, targetM5BarTime);
        this.lastDisplayStartM5BarTime = displayStartM5BarTime;
        this.lastCalculatedBarTime = barTimes[0];
        labels.drawLatestRankLabels(barCount, barTimes, displayStartM5BarTime);
        this.rankAndRibbonOwnerReady = false;
        drawRankAndRibbon();
        context.chartRedrawRequest.request();
        context.logger.info(__FUNCTION__, StringFormat(
            "rank history manually reloaded. points=%d", provider.getRankPointCount()
        ));

        return true;
    }

    /**
     * 同じチャートでAND帯を有効にした最上段のインジケータか判定する。
     * 通常チャートはチャート変更・定期確認まで結果を保持し、テスターは都度判定する。
     * 対象未検出や取得失敗の場合は結果を確定せず、次回に再試行する。
     *
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は再取得する。
     * @return このインスタンスが描画を担当する場合true。
     */
    bool isRankAndRibbonOwner(const int fromSubWindow = -1) {
        bool useCachedOwner = !Util::isStrategyTester();
        if (useCachedOwner && this.rankAndRibbonOwnerReady) {
            return this.rankAndRibbonOwner;
        }

        this.rankAndRibbonOwnerReady = false;
        this.rankAndRibbonOwner = false;
        int currentSubWindow = fromSubWindow;
        if (currentSubWindow <= 0) {
            currentSubWindow = ChartWindowFind();
        }

        if (currentSubWindow <= 0) {
            return false;
        }

        int windowCount = (int)ChartGetInteger(ChartID(), CHART_WINDOWS_TOTAL);

        for (int i = 1; i < windowCount; i++) {
            int indicatorCount = ChartIndicatorsTotal(ChartID(), i);
            if (indicatorCount < 0) {
                return false;
            }

            for (int j = 0; j < indicatorCount; j++) {
                string indicatorName = ChartIndicatorName(ChartID(), i, j);
                if (indicatorName == "") {
                    return false;
                }

                if (StringFind(indicatorName, "Currency Strength Rank AND ") == 0) {
                    this.rankAndRibbonOwner = i == currentSubWindow
                        && indicatorName == context.indicatorShortName;
                    this.rankAndRibbonOwnerReady = useCachedOwner;

                    return this.rankAndRibbonOwner;
                }
            }
        }

        return false;
    }

    /**
     * 保存済み順位からメインチャート下端のAND帯を更新する。
     *
     * @param fromForce 全再構築など、表示範囲が同じでも再描画する場合true。
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は担当判定時に再取得する。
     */
    void drawRankAndRibbon(const bool fromForce = false, const int fromSubWindow = -1) {
        context.rankRibbonTooltipDirty = false;
        if (context.rankAndRibbonDraw == NULL) {
            return;
        }

        if (!provider.rankPointCacheReady || !isRankAndRibbonOwner(fromSubWindow)) {
            context.rankAndRibbonDraw.clear();

            return;
        }

        if (!context.rankAndRibbonDraw.draw(
            provider.rankPoints,
            provider.lastQueryTargetM5BarTime,
            rankSignalHighlightDifference,
            fromForce,
            provider.rankPointStartIndex
        )) {
            context.logger.error(__FUNCTION__, "rank AND ribbon draw failed");
        }
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_HISTORY_CONTROLLER_MQH
