//+------------------------------------------------------------------+
//|                   CurrencyStrengthRankDeltaHistoryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_DELTA_HISTORY_CONTROLLER_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_DELTA_HISTORY_CONTROLLER_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Draw\Cache\DrawChartVisibility.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\RankDelta\DrawCurrencyStrengthRankDeltaCleanup.mqh>
#include <Mstng\Draw\Strength\RankDelta\DrawCurrencyStrengthRankDeltaPanel.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapCoordinates.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapFill.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapLabels.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapSchedule.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankDeltaHistory\CurrencyStrengthRankDeltaTiming.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthVersion.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryRefreshPolicy.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaEvaluator.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaHistoryProvider.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankPeriodUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 各足の順位差を表示する集計期間。
 */
enum CurrencyStrengthRankDeltaPeriod {
    CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM = 0, // 長中期
    CURRENCY_STRENGTH_RANK_DELTA_MEDIUM_SHORT = 1 // 中短期
};

/** v1.03の境界バッファ値を維持するための微小オフセット。 */
const double fillZeroOffset = 0.00000001;

/** 通常チャートの同一M5枠を再確認する間隔。 */
const ulong refreshMilliseconds = 60000;

/**
 * 順位差の履歴・表示バッファと描画予約をインジケーターごとに管理する。
 */
class CurrencyStrengthRankDeltaHistoryController {
public:
    /**
     * 保持状態を初期化する。
     */
    CurrencyStrengthRankDeltaHistoryController() {
        this.provider = NULL;
        this.panel = NULL;
        this.fill = NULL;
        this.rankLabels = NULL;
        this.isTester = false;
        this.baseCurrency = "";
        this.quoteCurrency = "";
        this.lastQueryTarget = 0;
        this.lastQueryTicks = 0;
        this.lastDisplayStart = 0;
        this.lastBarTime = 0;
        this.lastRatesTotal = 0;
        this.forceRebuild = false;
        this.panelDirty = true;
        this.fillDirty = true;
        this.rankLabelsDirty = true;
        this.displayCleanupPending = true;
        this.lastObjectAudit = 0;
        this.panelTitle = "";
        this.panelValue = "順位データ待ち";
        this.panelSource = "未取得";
        this.panelTooltip = "";
        this.panelValueColor = clrSilver;
        this.reloadMessage = "";
        this.queryInterval = refreshMilliseconds;
    }

    /**
     * 新規インジケーターを初期化する。
     *
     * @return 初期化結果。
     */
    int onInit(const CurrencyStrengthRankDeltaPeriod fromPeriod, const int fromDays,
            const int fromHeight, const CurrencyStrengthRankDatabaseProfile fromProfile,
            const CurrencyStrengthVoteWeightMode fromWeightMode, const string fromFileName,
            const bool fromSplitByYear, const bool fromUseCommonFolder, const double fromLabelGap) {
        this.periodMode = fromPeriod;
        this.displayDays = fromDays;

        isTester = Util::isStrategyTester();
        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            Print("CurrencyStrengthRankDeltaHistory does not support optimization");

            return INIT_FAILED;
        }

        if (displayDays < 1 || displayDays > 366 || fromHeight < 0
                || !MathIsValidNumber(fromLabelGap) || fromLabelGap < 0.0
                || fromFileName == ""
                || (periodMode != CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM
                    && periodMode != CURRENCY_STRENGTH_RANK_DELTA_MEDIUM_SHORT)
                || (int)fromProfile < 0 || (int)fromProfile > 3
                || !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(fromWeightMode)
                || (isTester && !fromUseCommonFolder)) {
            return INIT_PARAMETERS_INCORRECT;
        }

        logger.setLevel(LOG_INFO);
        CurrencyStrengthPairInfo pair;
        pair.load(_Symbol);
        baseCurrency = pair.baseCurrency;
        quoteCurrency = pair.quoteCurrency;
        if (!pair.isDistinctPair()) {
            logger.error(__FUNCTION__, "symbol currency resolution failed");

            return INIT_FAILED;
        }

        if (!initializeBuffers()) {
            return INIT_FAILED;
        }

        string periodText = CurrencyStrengthRankPeriodUtil::displayLabel(
            periodMode == CURRENCY_STRENGTH_RANK_DELTA_MEDIUM_SHORT);


        panelTitle = CurrencyStrengthRankPeriodUtil::panelTitle(periodText, fromWeightMode) + "｜順位差";
        string shortName = "Rank Gap " + baseCurrency + "/" + quoteCurrency + " " + panelTitle;
        IndicatorSetString(INDICATOR_SHORTNAME, shortName);
        IndicatorSetInteger(INDICATOR_DIGITS, 0);
        if (fromHeight > 0 && !IndicatorSetInteger(INDICATOR_HEIGHT, fromHeight)) {
            return INIT_FAILED;
        }

        provider = new CurrencyStrengthRankDeltaHistoryProvider(
            fromFileName, fromSplitByYear, fromUseCommonFolder,
            fromProfile, fromWeightMode, isTester, baseCurrency, quoteCurrency);
        string objectSuffix = StringFormat("%d_%I64u", (int)periodMode, GetMicrosecondCount());
        panel = new DrawCurrencyStrengthRankDeltaPanel(ChartID(), objectSuffix, GetPointer(redrawRequest));
        fill = new DrawCurrencyStrengthRankGapFill(ChartID(), objectSuffix, GetPointer(redrawRequest));
        if (provider == NULL || panel == NULL || fill == NULL) {
            return INIT_FAILED;
        }

        if (periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM) {
            rankLabels = new DrawCurrencyStrengthRankGapLabels(ChartID(), objectSuffix,
                baseCurrency, quoteCurrency, GetPointer(redrawRequest), fromLabelGap, panel, shortName);
            if (rankLabels == NULL) {
                return INIT_FAILED;
            }
        }

        drawSchedule.reset(GetTickCount64());
        if (!isTester && !EventSetMillisecondTimer(100)) {
            return INIT_FAILED;
        }

        if (!isTester) {
            exchange.initialize(periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM,
                fromFileName, fromSplitByYear, fromUseCommonFolder, (int)fromProfile, (int)fromWeightMode, fromDays);
            visibility.refresh(GetTickCount64());
            timing.reset();
            logger.info(__FUNCTION__, "rankGap v" + CURRENCY_STRENGTH_RANK_DELTA_HISTORY_VERSION + " " + panelTitle);
        }

        return INIT_SUCCEEDED;
    }

    /**
     * このインスタンスが所有する表示とDB参照を終了する。
     */
    void onDeinit(const int fromReason) {
        EventKillTimer();
        if (!isTester) {
            exchange.cleanup(true);
            timing.report(logger, panelTitle, true);
        }


        drawSchedule.reset(0);
        coordinates.clear();
        if (rankLabels != NULL) {
            delete rankLabels;
            rankLabels = NULL;
        }

        if (fill != NULL) {
            delete fill;
            fill = NULL;
        }

        if (panel != NULL) {
            delete panel;
            panel = NULL;
        }

        if (provider != NULL) {
            delete provider;
            provider = NULL;
        }

        redrawRequest.flush(ChartID());
    }

    /**
     * 時刻列と保存済みM5履歴から、必要な範囲だけ表示を更新する。
     */
    int onCalculate(const int ratesTotal, const int previousCalculated, const datetime &time[]) {
        if (ratesTotal <= 0 || provider == NULL) {
            return 0;
        }

        ArraySetAsSeries(time, true);
        datetime targetTime = getTargetTime(time[0]);
        datetime displayStart = getDisplayStart(targetTime);
        bool changed = false;
        datetime changedStart = targetTime;
        bool refreshed = false;
        if (CurrencyStrengthHistoryRefreshPolicy::due(
                lastQueryTarget, targetTime, isTester, lastQueryTicks, queryInterval)) {
            refreshHistory(targetTime, displayStart, false, changedStart, changed);
            refreshed = true;
        }

        bool fullRefresh = previousCalculated <= 0 || previousCalculated > ratesTotal
            || lastDisplayStart <= 0 || displayStart < lastDisplayStart
            || time[0] < lastBarTime || forceRebuild
            || (time[0] == lastBarTime && ratesTotal != lastRatesTotal);
        bool chartChanged = time[0] != lastBarTime || ratesTotal != previousCalculated;
        if (fullRefresh || changed || chartChanged || displayStart != lastDisplayStart) {
            updateBuffers(ratesTotal, previousCalculated, time, displayStart, targetTime,
                fullRefresh, changed, changedStart);
            lastDisplayStart = displayStart;
            lastBarTime = time[0];
            lastRatesTotal = ratesTotal;
            forceRebuild = false;
            updatePanelText(targetTime);
            redrawRequest.request();
        } else if (refreshed) {
            updatePanelText(targetTime);
        }

        // データ更新は続け、画面変更の保留中は最新バッファをタイマー側でまとめて描く。
        if (isTester || !drawSchedule.isPending()) {
            drawDisplay(false);
        }

        if (!isTester) {
            timing.report(logger, panelTitle, false);
        }

        return ratesTotal;
    }

    /**
     * 予約描画・10秒ごとの表示確認・通常2秒ごとのラベル部分巡回を処理する。DBは取得しない。
     */
    void onTimer() {
        if (isTester) {
            return;
        }

        exchange.cleanup(false);
        bool wasHidden = visibility.canDefer();
        ulong now = GetTickCount64();
        visibility.refresh(now);
        if (visibility.canDefer()) {
            return;
        }

        if (wasHidden) {
            drawSchedule.reset(now);
        }

        if (drawSchedule.takeDue(now) || wasHidden) {
            drawDisplay(true);

            return;
        }

        checkRankLabelObjects();
    }

    /**
     * 自分の再読込ボタンとサブウィンドウ構成変更を処理する。
     */
    void onChartEvent(const int fromEventId, const long &fromLongValue,
        const double &fromDoubleValue, const string &fromStringValue) {
        if (fromEventId == CHARTEVENT_OBJECT_CLICK && panel != NULL
                && panel.handleReloadClick(fromStringValue)) {
            visibility.reset();
            lastObjectAudit = 0;
            reloadHistory();
            drawSchedule.reset(GetTickCount64());
            drawDisplay(true);

            return;
        } else if (fromEventId != CHARTEVENT_CHART_CHANGE) {
            return;
        }

        if (!isTester) {
            drawSchedule.request(GetTickCount64());

            return;
        }

        drawDisplay(true);
    }

private:
    /** 順位の集計期間。 */
    CurrencyStrengthRankDeltaPeriod periodMode;

    /** M5時刻からさかのぼる表示日数。 */
    int displayDays;

    /** v1.03互換の順位差側境界。Canvas描画からは参照しない。 */
    double gapFillBuffer[];

    /** v1.03互換のゼロ側境界。Canvas描画からは参照しない。 */
    double zeroFillBuffer[];

    /** 各足の符号付き順位差。0も有効値。 */
    double gapBuffer[];

    /** 順位差の正負・ゼロに対応する折れ線の色番号。 */
    double gapColorBuffer[];

    /** 同じ足の基軸通貨順位。Data Windowへ表示する。 */
    double baseRankBuffer[];

    /** 同じ足の決済通貨順位。Data Windowへ表示する。 */
    double quoteRankBuffer[];

    /** 順位差と同じインデックスのチャート足時刻。Canvas座標変換に使う。 */
    double barTimeBuffer[];

    /** DB履歴の取得と保持を担当する。 */
    CurrencyStrengthRankDeltaHistoryProvider *provider;

    /** 同じチャートの長中期と中短期の検索結果転送。 */
    CurrencyStrengthRankDeltaExchange exchange;

    /** 右上の状態表示と再読込ボタン。 */
    DrawCurrencyStrengthRankDeltaPanel *panel;

    /** 表示中の区間だけを前足比で塗り分ける。 */
    DrawCurrencyStrengthRankGapFill *fill;

    /** 長中期の順位差が変化した足に両通貨順位・順位差・前足比を表示する。 */
    DrawCurrencyStrengthRankGapLabels *rankLabels;

    /** 1回の描画処理内で塗りと順位文字が共有する座標。 */
    DrawCurrencyStrengthRankGapCoordinates coordinates;

    /** スクロール中の描画要求と10秒ごとの表示確認をまとめる。 */
    DrawCurrencyStrengthRankGapSchedule drawSchedule;

    /** 最大化した背面と最小化したチャートだけを描画保留にする。 */
    DrawChartVisibility visibility;

    /** イベント内の再描画要求をまとめる。 */
    ChartRedrawRequest redrawRequest;

    /** 取得失敗等を記録するロガー。 */
    Logger logger;

    /** 順位差の負荷計測。 */
    CurrencyStrengthRankDeltaTiming timing;

    /** 実行時のテスター判定。 */
    bool isTester;

    /** 通貨ペアの基軸通貨。 */
    string baseCurrency;

    /** 通貨ペアの決済通貨。 */
    string quoteCurrency;

    /** 直近のDB取得を試みたM5時刻。失敗時も再試行間隔を守る。 */
    datetime lastQueryTarget;

    /** 直近の取得開始時点の経過ミリ秒。 */
    ulong lastQueryTicks;

    /** 前回表示した最古のM5時刻。 */
    datetime lastDisplayStart;

    /** 最後に計算したチャートの最新足時刻。 */
    datetime lastBarTime;

    /** 最後に計算したバッファ件数。 */
    int lastRatesTotal;

    /** 再読込後に全バッファの再反映が必要な場合true。 */
    bool forceRebuild;

    /** パネルの反映・再試行が必要な場合true。 */
    bool panelDirty;

    /** 順位差または表示範囲の変更を塗りへ反映する必要がある場合true。 */
    bool fillDirty;

    /** 順位または表示範囲の変更を数値ラベルへ反映する場合true。 */
    bool rankLabelsDirty;

    /** 初回描画前に以前の表示を回収する必要がある場合true。 */
    bool displayCleanupPending;

    /** Canvas・状態欄の存在をまとめて確認した時刻。 */
    ulong lastObjectAudit;

    /** 再試行用に保持するパネル見出し。 */
    string panelTitle;

    /** 再試行用に保持する順位差と前足比の文字列。 */
    string panelValue;

    /** 再試行用に保持する取得元と基準時刻。 */
    string panelSource;

    /** 再試行用に保持する同じ足の順位情報と説明。 */
    string panelTooltip;

    /** 再試行用に保持する順位差の文字色。 */
    color panelValueColor;

    /** 手動再読込でのチャート足取得失敗を説明する。 */
    string reloadMessage;

    /** 順位の到着待ちだけ再試行間隔を短縮する。 */
    ulong queryInterval;

    /**
     * 無操作中もラベルの存在確認を分散し、欠損を検出した場合だけ復旧描画する。
     */
    void checkRankLabelObjects() {
        if (drawSchedule.isPending() || rankLabels == NULL || !rankLabels.needsObjectCheck()) {
            return;
        }

        ulong started = GetMicrosecondCount();
        bool ready = rankLabels.checkObjects(ChartWindowFind());
        timing.checks.record(started);
        if (!ready) {
            rankLabelsDirty = true;
            drawDisplay(false);
        }
    }

    /**
     * 同じイベントの塗り・パネル・文字を一組で描き、座標と再描画要求を共有する。
     */
    void drawDisplay(const bool fromCheckViewport) {
        if (!fromCheckViewport && !panelDirty && !fillDirty && (rankLabels == NULL || !rankLabelsDirty)) {
            return;
        }

        if (!isTester && visibility.canDefer()) {
            timing.deferred++;

            return;
        }

        ulong started = GetMicrosecondCount();
        int subWindow = ChartWindowFind();
        timing.window.record(started);
        if (subWindow <= 0 || !prepareDisplay(subWindow)) {
            timing.display.record(started);

            return;
        }

        // 連続スクロール中の同期照会を抑える。通常の10秒確認と手動再読込は維持する。
        ulong now = GetTickCount64();
        bool verify = isTester || lastObjectAudit == 0 || now < lastObjectAudit
            || (fromCheckViewport && now - lastObjectAudit >= 2000);
        bool checkPanelBounds = panelDirty || fromCheckViewport;

        coordinates.beginFrame();
        drawFill(subWindow, fromCheckViewport, verify);
        drawPanel(subWindow, fromCheckViewport, verify);
        drawRankLabels(subWindow, checkPanelBounds);
        if (verify && fromCheckViewport && !panelDirty && !fillDirty) {
            lastObjectAudit = now;
        }

        ulong flushStarted = GetMicrosecondCount();
        redrawRequest.flush(ChartID());
        timing.flush.record(flushStarted);
        timing.display.record(started);
    }

    /**
     * サブ画面の標準水平レベルの位置・色・線種を設定する。
     */
    bool setRankGapLevel(const int fromIndex, const double fromValue, const color fromColor,
            const ENUM_LINE_STYLE fromStyle) {
        return IndicatorSetDouble(INDICATOR_LEVELVALUE, fromIndex, fromValue)
            && IndicatorSetInteger(INDICATOR_LEVELCOLOR, fromIndex, fromColor)
            && IndicatorSetInteger(INDICATOR_LEVELSTYLE, fromIndex, fromStyle)
            && IndicatorSetInteger(INDICATOR_LEVELWIDTH, fromIndex, 1);
    }

    /**
     * 公開済みのバッファ番号を維持し、折れ線とCanvas用の足時刻を登録する。
     */
    bool initializeBuffers() {
        // 保存済みの描画設定がある場合も、順位差と両通貨順位の対応を維持する。
        if (!PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_COLOR_LINE)
                || !PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(2, PLOT_LINE_WIDTH, 2)
                || !PlotIndexSetInteger(2, PLOT_COLOR_INDEXES, 3)
                || !PlotIndexSetInteger(2, PLOT_LINE_COLOR, 0, clrAqua)
                || !PlotIndexSetInteger(2, PLOT_LINE_COLOR, 1, clrHotPink)
                || !PlotIndexSetInteger(2, PLOT_LINE_COLOR, 2, clrGray)
                || !IndicatorSetDouble(INDICATOR_MINIMUM, -11.0)
                || !IndicatorSetDouble(INDICATOR_MAXIMUM, 11.0)
                || !IndicatorSetInteger(INDICATOR_LEVELS, 5)
                || !setRankGapLevel(0, 0.0, clrDimGray, STYLE_DOT)
                || !setRankGapLevel(1, 7.0, clrGray, STYLE_DASH)
                || !setRankGapLevel(2, -7.0, clrGray, STYLE_DASH)
                || !setRankGapLevel(3, 4.0, clrCadetBlue, STYLE_DOT)
                || !setRankGapLevel(4, -4.0, clrPaleVioletRed, STYLE_DOT)) {
            return false;
        }

        if (!SetIndexBuffer(0, gapFillBuffer, INDICATOR_DATA)
                || !SetIndexBuffer(1, zeroFillBuffer, INDICATOR_DATA)
                || !SetIndexBuffer(2, gapBuffer, INDICATOR_DATA)
                || !SetIndexBuffer(3, gapColorBuffer, INDICATOR_COLOR_INDEX)
                || !SetIndexBuffer(4, baseRankBuffer, INDICATOR_DATA)
                || !SetIndexBuffer(5, quoteRankBuffer, INDICATOR_DATA)
                || !SetIndexBuffer(6, barTimeBuffer, INDICATOR_CALCULATIONS)) {
            return false;
        }

        ArraySetAsSeries(gapFillBuffer, true);
        ArraySetAsSeries(zeroFillBuffer, true);
        ArraySetAsSeries(gapBuffer, true);
        ArraySetAsSeries(gapColorBuffer, true);
        ArraySetAsSeries(baseRankBuffer, true);
        ArraySetAsSeries(quoteRankBuffer, true);
        ArraySetAsSeries(barTimeBuffer, true);
        for (int i = 0; i < 5; i++) {
            if (!PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE)) {
                return false;
            }
        }

        if (!PlotIndexSetString(0, PLOT_LABEL, "Rank Gap Boundary")
                || !PlotIndexSetString(1, PLOT_LABEL, "Zero Boundary")
                || !PlotIndexSetString(2, PLOT_LABEL, "Rank Gap")
                || !PlotIndexSetString(3, PLOT_LABEL, baseCurrency + " Rank")
                || !PlotIndexSetString(4, PLOT_LABEL, quoteCurrency + " Rank")
                || !PlotIndexSetInteger(0, PLOT_SHOW_DATA, false)
                || !PlotIndexSetInteger(1, PLOT_SHOW_DATA, false)
                || !PlotIndexSetInteger(2, PLOT_SHOW_DATA, true)
                || !PlotIndexSetInteger(3, PLOT_SHOW_DATA, true)
                || !PlotIndexSetInteger(4, PLOT_SHOW_DATA, true)) {
            return false;
        }

        return true;
    }

    /**
     * M5開始時刻へ切り下げる。
     */
    datetime floorToM5(const datetime fromTime) {
        return CurrencyStrengthHistoryTime::floorToM5(fromTime);
    }

    /**
     * 未来のDB履歴を使用しないための取得上限を返す。
     */
    datetime getTargetTime(const datetime fromFallbackTime) {
        return CurrencyStrengthHistoryTime::target(fromFallbackTime);
    }

    /**
     * 表示期間の先頭を求める。
     */
    datetime getDisplayStart(const datetime fromTargetTime) {
        return CurrencyStrengthHistoryTime::displayStart(fromTargetTime, displayDays, M5_BAR_SECONDS);
    }

    /**
     * 再試行間隔を記録し、表示期間内の順位履歴を取得する。
     */
    bool refreshHistory(const datetime fromTargetTime, const datetime fromDisplayStart,
        const bool fromForce, datetime &fromChangedStart, bool &fromChanged) {
        bool newTarget = lastQueryTarget != fromTargetTime;
        lastQueryTarget = fromTargetTime;
        lastQueryTicks = GetTickCount64();

        ulong started = GetMicrosecondCount();
        bool success = false;
        if (isTester) {
            success = provider.refresh(fromDisplayStart, fromTargetTime, fromForce, fromChangedStart, fromChanged);
        } else {
            bool recovering = provider.hasError();
            bool skipped = false;
            success = provider.refreshForChart(fromDisplayStart, fromTargetTime, fromForce,
                fromChangedStart, fromChanged, skipped, GetPointer(exchange));
            if (skipped) {
                timing.unchanged++;
            } else if (success && !fromForce && !recovering && exchange.wasReceived()) {
                timing.shared++;
            }

            bool available = success && hasTargetRanks(fromTargetTime);
            if (success && !available) {
                timing.missing++;
            }

            queryInterval = nextQueryInterval(available, newTarget || fromForce);
        }

        timing.history.record(started);
        if (!success) {
            timing.failures++;
        }

        return success;
    }

    /**
     * 指定したM5枠に両通貨の有効順位があるか確認する。
     */
    bool hasTargetRanks(const datetime fromTarget) {
        int baseRank = 0;
        int quoteRank = 0;
        int gap = 0;
        int current = ArraySize(provider.points) - 1;
        if (current < provider.startIndex || provider.points[current].m5BarTime != fromTarget) {
            return false;
        }

        return CurrencyStrengthRankDeltaEvaluator::evaluateGap(provider.points, provider.startIndex,
            fromTarget, periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM,
            baseRank, quoteRank, gap, current);
    }

    /**
     * 新しいM5枠の欠損は5秒から段階的に待ち、取得後は通常間隔へ戻す。
     */
    ulong nextQueryInterval(const bool fromAvailable, const bool fromReset) {
        return CurrencyStrengthHistoryRefreshPolicy::interval(
            refreshMilliseconds, fromAvailable, fromReset, queryInterval);
    }

    /**
     * 既存バッファを空値へ初期化し、表示期間だけ計算する。
     * 履歴点が変わった時刻以降と新規足を更新する。
     */
    void updateBuffers(const int fromRatesTotal, const int fromPreviousCalculated,
        const datetime &fromTime[], const datetime fromDisplayStart, const datetime fromTargetTime,
        const bool fromFullRefresh, const bool fromChanged, const datetime fromChangedStart) {
        ulong started = GetMicrosecondCount();
        fillDirty = true;
        rankLabelsDirty = true;
        if (fromFullRefresh) {
            // 公開済みの境界バッファは欠損0、順位差は欠損EMPTY_VALUEを維持する。
            ArrayInitialize(gapFillBuffer, 0.0);
            ArrayInitialize(zeroFillBuffer, 0.0);
            ArrayInitialize(gapBuffer, EMPTY_VALUE);
            ArrayInitialize(gapColorBuffer, 0.0);
            ArrayInitialize(baseRankBuffer, EMPTY_VALUE);
            ArrayInitialize(quoteRankBuffer, EMPTY_VALUE);
            ArrayInitialize(barTimeBuffer, 0.0);
        }

        int newCount = MathMax(1, fromRatesTotal - fromPreviousCalculated + 1);
        datetime cachedTime = 0;
        int cachedBufferIndex = -1;
        int currentIndex = -1;
        for (int i = 0; i < fromRatesTotal; i++) {
            datetime barTime = floorToM5(fromTime[i]);
            if (!fromFullRefresh && i >= newCount
                    && (!fromChanged || barTime < fromChangedStart)) {
                break;
            }

            if (barTime < fromDisplayStart) {
                if (!fromFullRefresh) {
                    for (int j = i; j < MathMin(newCount, fromRatesTotal); j++) {
                        clearBuffer(j);
                    }
                }

                break;
            }

            if (cachedBufferIndex >= 0 && cachedTime == barTime) {
                gapFillBuffer[i] = gapFillBuffer[cachedBufferIndex];
                zeroFillBuffer[i] = zeroFillBuffer[cachedBufferIndex];
                gapBuffer[i] = gapBuffer[cachedBufferIndex];
                gapColorBuffer[i] = gapColorBuffer[cachedBufferIndex];
                baseRankBuffer[i] = baseRankBuffer[cachedBufferIndex];
                quoteRankBuffer[i] = quoteRankBuffer[cachedBufferIndex];
            } else {
                clearBuffer(i);
                int baseRank = 0;
                int quoteRank = 0;
                int gap = 0;
                if (barTime <= fromTargetTime && CurrencyStrengthRankDeltaEvaluator::evaluateGap(
                        provider.points, provider.startIndex, barTime,
                        periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM,
                        baseRank, quoteRank, gap, currentIndex)) {
                    // v1.03互換の境界値。塗り自体は順位差と足時刻から描画する。
                    gapFillBuffer[i] = gap + fillZeroOffset;
                    zeroFillBuffer[i] = fillZeroOffset;
                    gapBuffer[i] = gap;
                    baseRankBuffer[i] = baseRank;
                    quoteRankBuffer[i] = quoteRank;
                    if (gap < 0) {
                        gapColorBuffer[i] = 1;
                    } else if (gap == 0) {
                        gapColorBuffer[i] = 2;
                    }
                }

                cachedTime = barTime;
                cachedBufferIndex = i;
            }

            // M1の順位差は再利用するが、前足比は隣接するチャート足で判定する。
            barTimeBuffer[i] = (double)fromTime[i];
        }

        if (!fromFullRefresh && fromDisplayStart > lastDisplayStart) {
            int leftIndex = 0;
            int rightIndex = fromRatesTotal;
            while (leftIndex < rightIndex) {
                int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
                if (floorToM5(fromTime[middleIndex]) >= fromDisplayStart) {
                    leftIndex = middleIndex + 1;
                } else {
                    rightIndex = middleIndex;
                }
            }

            for (int i = leftIndex; i < fromRatesTotal; i++) {
                if (floorToM5(fromTime[i]) < lastDisplayStart) {
                    break;
                }

                clearBuffer(i);
            }
        }

        timing.buffers.record(started);
    }

    /**
     * 指定バーを欠損表示へ戻す。
     */
    void clearBuffer(const int fromIndex) {
        gapFillBuffer[fromIndex] = 0.0;
        zeroFillBuffer[fromIndex] = 0.0;
        gapBuffer[fromIndex] = EMPTY_VALUE;
        gapColorBuffer[fromIndex] = 0;
        baseRankBuffer[fromIndex] = EMPTY_VALUE;
        quoteRankBuffer[fromIndex] = EMPTY_VALUE;
        barTimeBuffer[fromIndex] = 0.0;
    }

    /**
     * 最新のチャート足に描画したM5時刻を基準に、両通貨の順位差と取得元を説明する。
     */
    void updatePanelText(const datetime fromTargetTime) {
        string previousValue = panelValue;
        string previousSource = panelSource;
        string previousTooltip = panelTooltip;
        color previousColor = panelValueColor;
        datetime sampleTime = floorToM5(lastBarTime);
        int baseRank = 0;
        int quoteRank = 0;
        int gap = 0;
        int currentIndex = -1;
        bool available = sampleTime >= lastDisplayStart && sampleTime <= fromTargetTime
            && CurrencyStrengthRankDeltaEvaluator::evaluateGap(provider.points, provider.startIndex,
                sampleTime, periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM,
                baseRank, quoteRank, gap, currentIndex);
        panelValue = "順位データ不足";
        panelValueColor = clrSilver;
        panelSource = provider.getStatusText();
        panelTooltip = "各足の順位差 = 決済通貨順位 - 基軸通貨順位"
            + StringFormat("\n対象通貨：%s/%s / 順位差：-7～+7 / 縦軸：-11～+11", baseCurrency, quoteCurrency)
            + "\n線：水色＝基軸通貨優位 / ピンク＝決済通貨優位 / 灰色＝同順位"
            + "\n塗り：前足より上昇＝青緑 / 低下＝ピンク / 同じ＝直前の色を維持"
            + "\n方向不明の横ばいは灰色。欠損区間では色の引き継ぎをリセット。"
            + "\n前足比 = 今のチャート足の順位差 - 1本前のチャート足の順位差"
            + "\n前足から今の足までを同じ色で塗る。0をまたいでも増減の色を維持。"
            + "\n比較できない区間は塗らない。欠損箇所では線もつながない。"
            + "\nその足の両通貨順位がそろえば表示。M1は同じM5枠、M15以上は足開始時点。"
            + "\nM1の同じM5枠内は前足比0でも色を維持。両端とも順位差0なら面積なし。"
            + "\n取得状態：" + provider.getStatusText();
        if (periodMode == CURRENCY_STRENGTH_RANK_DELTA_LONG_MEDIUM) {
            panelTooltip += "\n順位差の変化点：塗りの上に" + baseCurrency + "順位、下に"
                + quoteCurrency + "順位を各通貨色で表示。";
        }

        if (sampleTime > 0) {
            panelTooltip += "\n基準時刻 SRV：" + TimeUtil::formatYyyymmddhhmiss(sampleTime);
        }

        if (available) {
            panelValue = StringFormat("順位差 %+d｜前足比 --", gap);
            panelTooltip += StringFormat("\n通貨順位：%s %d位 / %s %d位",
                baseCurrency, baseRank, quoteCurrency, quoteRank);
            if (!forceRebuild && ArraySize(gapBuffer) > 1 && gapBuffer[0] != EMPTY_VALUE
                    && gapBuffer[1] != EMPTY_VALUE && (datetime)barTimeBuffer[0] == lastBarTime
                    && barTimeBuffer[1] > 0 && barTimeBuffer[1] < barTimeBuffer[0]) {
                int change = gap - (int)gapBuffer[1];
                panelValue = StringFormat("順位差 %+d｜前足比 %+d", gap, change);
                panelTooltip += StringFormat("\n前足の順位差：%+d / 前足比：%+d",
                    (int)gapBuffer[1], change);
                panelTooltip += "\n前足の基準時刻 SRV："
                    + TimeUtil::formatYyyymmddhhmiss(floorToM5((datetime)barTimeBuffer[1]));
            } else {
                panelTooltip += "\n前足比：比較データなし（塗りなし）";
            }

            if (gap > 0) {
                panelValueColor = clrAqua;
            } else if (gap < 0) {
                panelValueColor = clrHotPink;
            }

            string source = provider.points[currentIndex].sourceMode;
            panelSource = TimeUtil::formatYyyymmddhhmiss(sampleTime) + " SRV｜" + source;
            panelTooltip += "\n取得元：" + source;
            if (provider.hasError()) {
                panelSource = "前回履歴を表示｜" + provider.getStatusText();
            }
        } else if (provider.hasError()) {
            panelValueColor = clrOrange;
        }

        if (reloadMessage != "") {
            panelTooltip += "\n再読込：" + reloadMessage;
        }

        // 前回失敗・描画予約中の変更は、同じ内容を受けても解除しない。
        panelDirty = panelDirty || panelValue != previousValue || panelValueColor != previousColor
            || panelSource != previousSource || panelTooltip != previousTooltip;
    }

    /**
     * 初回だけ再初期化前の古い表示を回収する。
     *
     * @return 描画を開始できる場合true。
     */
    bool prepareDisplay(const int fromSubWindow) {
        if (!displayCleanupPending) {
            return true;
        }

        if (!DrawCurrencyStrengthRankDeltaCleanup::prepare(ChartID(), fromSubWindow)) {
            return false;
        }

        displayCleanupPending = false;
        redrawRequest.request();

        return true;
    }

    /**
     * データ変更時と画面確認時だけ塗りを反映し、失敗時は次回に再試行する。
     */
    void drawFill(const int fromSubWindow, const bool fromCheckViewport, const bool fromVerify) {
        if (fill == NULL || (!fillDirty && !fromCheckViewport)) {
            return;
        }

        ulong started = GetMicrosecondCount();
        fillDirty = !fill.draw(fromSubWindow, gapBuffer, barTimeBuffer, fillDirty,
            GetPointer(coordinates), fromVerify);
        timing.fill.record(started);
    }

    /**
     * 長中期の数値ラベルをデータ変更時と画面確認時だけ反映する。
     */
    void drawRankLabels(const int fromSubWindow, const bool fromCheckViewport) {
        if (rankLabels == NULL || (!rankLabelsDirty && !fromCheckViewport)) {
            return;
        }

        ulong started = GetMicrosecondCount();
        rankLabelsDirty = !rankLabels.draw(fromSubWindow, gapBuffer,
            baseRankBuffer, quoteRankBuffer, barTimeBuffer, rankLabelsDirty, GetPointer(coordinates));
        timing.labels.record(started);
    }

    /**
     * 内容変更時と定期確認時だけパネルを反映し、失敗時は次回に再試行する。
     */
    void drawPanel(const int fromSubWindow, const bool fromCheckViewport, const bool fromVerify) {
        if ((!panelDirty && !fromCheckViewport) || panel == NULL) {
            return;
        }

        ulong started = GetMicrosecondCount();
        panelDirty = !panel.draw(fromSubWindow, panelTitle, panelValue, panelValueColor,
            panelSource, panelTooltip, !isTester, fromVerify);
        timing.panel.record(started);
    }

    /**
     * 明示操作でDBを開き直し、表示期間を再取得する。
     * チャート足が変わった場合は次のOnCalculateで再反映する。
     */
    void reloadHistory() {
        if (isTester || provider == NULL || lastBarTime <= 0) {
            return;
        }

        datetime targetTime = getTargetTime(lastBarTime);
        datetime displayStart = getDisplayStart(targetTime);
        datetime changedStart = displayStart;
        bool changed = false;
        exchange.cleanup(true);
        provider.reopenDatabase();
        if (!refreshHistory(targetTime, displayStart, true, changedStart, changed)) {
            reloadMessage = "取得失敗。前回表示を保持";
            updatePanelText(targetTime);

            return;
        }

        forceRebuild = true;
        datetime barTimes[];
        ArraySetAsSeries(barTimes, true);
        int barCount = ArraySize(gapBuffer);
        int boundary = iBarShift(_Symbol, _Period, displayStart, false);
        int copyCount = barCount;
        if (boundary >= 0) {
            copyCount = MathMin(barCount, boundary + 1);
        }

        if (copyCount <= 0 || CopyTime(_Symbol, _Period, 0, copyCount, barTimes) != copyCount
                || barTimes[0] != lastBarTime || barCount != lastRatesTotal) {
            reloadMessage = "取得済み。チャート足の更新後に再表示";
            updatePanelText(targetTime);

            return;
        }

        updateBuffers(copyCount, 0, barTimes, displayStart, targetTime, true, true, displayStart);
        lastDisplayStart = displayStart;
        forceRebuild = false;
        reloadMessage = "成功";
        updatePanelText(targetTime);
        redrawRequest.request();
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_DELTA_HISTORY_CONTROLLER_MQH
