//+------------------------------------------------------------------+
//|                                   ZigZagElliotListController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIST_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIST_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Summary\DrawAlignedElliotAllList.mqh>
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllController.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListRetryDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/**
 * 複数通貨Elliott一覧のライフサイクルと実行順序を管理するクラス。
 *
 * 全対象通貨を更新基準足の新規バーでMN1から分析し、指定開始足から
 * 表示足まで売買方向が一致した通貨をBUY、SELL別に描画する。
 */
class ZigZagElliotListController {
public:
    /**
     * 保持ポインタと実行状態を初期化する。
     */
    ZigZagElliotListController() {
        this.symbolNameInfoAll = NULL;
        this.oscillatorHandleManager = NULL;
        this.alignmentDecision = NULL;
        this.h1AlignmentDecision = NULL;
        this.drawer = NULL;
        this.h1Drawer = NULL;

        for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
            this.m15Drawers[i] = NULL;
        }

        this.alertAllController = NULL;
        this.initialized = false;
        this.executing = false;
        this.initialPanelCleanupAttempted = false;
        this.timerEnabled = false;
        this.isTester = false;
        this.testerHistoryWarmUpEnabled = false;
        this.hasPendingAnalysis = false;
        this.h1M5IndependentModeEnabled = false;
        this.m15AlignmentGroupsEnabled = false;
        this.updateTimeFrame = PERIOD_M5;
        this.lastProcessedBarTime = 0;
        this.lastTesterWarmUpCheckBarTime = 0;
        this.testerWarmUpCheckCount = 0;
        this.lastAnalysisWarmUpProgress = -1;
        this.pendingRetryCount = 0;
        this.maxPendingRetryCount = 3;
        this.retrySeconds = 2;
        ArrayResize(this.analysisTimeFrames, 0);
        ArrayResize(this.historyWarmUpTimeFrames, 0);
    }

    /**
     * 保持リソースを解放する。
     */
    ~ZigZagElliotListController() {
        this.destroy();
    }

    /**
     * 一覧基準の市場情報で複数通貨一覧を初期化する。
     *
     * @param fromMarketContext 一覧基準の市場コンテキスト
     * @param fromSortType 一覧の並び替え基準
     * @param fromAlignmentStartTimeFrame 一致判定の開始時間足
     * @param fromTesterHistoryWarmUpEnabled テスター履歴ゲートを使用する場合true
     * @param fromAlignmentRule 一致判定ルール
     * @param fromH1M5IndependentModeEnabled H1・M5独立2段表示の場合true
     * @param fromH1AlignmentStartTimeFrame H1一覧の一致判定開始時間足
     * @param fromH1AlignmentRule H1一覧の一致判定ルール
     * @param fromAlertConfig 全通貨Alert判定およびDB設定
     * @param fromAlertTesterStartTime TESTER設定の開始サーバー時刻
     * @param fromAlertTesterEvaluationStartTime TESTER Alert連続評価開始時刻
     * @param fromAlertTesterSaveStartTime TESTER Alert保存開始サーバー時刻
     * @param fromAlertTesterExpectedLastH1BarTime 収集対象の最終H1時刻
     * @param fromAlertTesterMinimumWarmUpH1Bars 保存前の最低連続評価本数
     * @param fromAlertTesterOneMinuteOhlcConfirmed 1 minute OHLC設定確認
     * @param fromD1Ema200Required D1固定一覧でD1 EMA200方向一致を必須にする場合true
     * @param fromH1D1AlignmentStartTimeFrame H1共通D1条件の開始足。PERIOD_CURRENTは無効
     * @param fromH1D1AlignmentRule H1共通D1条件の一致判定ルール
     * @return 初期化結果
     */
    int initialize(
        MarketContext &fromMarketContext,
        ElliotListSortType fromSortType,
        ENUM_TIMEFRAMES fromAlignmentStartTimeFrame,
        bool fromTesterHistoryWarmUpEnabled,
        ElliotDirectionAlignmentRule fromAlignmentRule,
        bool fromH1M5IndependentModeEnabled,
        ENUM_TIMEFRAMES fromH1AlignmentStartTimeFrame,
        ElliotDirectionAlignmentRule fromH1AlignmentRule,
        ZigZagElliotConfig &fromAlertConfig,
        const datetime fromAlertTesterStartTime,
        const datetime fromAlertTesterEvaluationStartTime,
        const datetime fromAlertTesterSaveStartTime,
        const datetime fromAlertTesterExpectedLastH1BarTime,
        const int fromAlertTesterMinimumWarmUpH1Bars,
        const bool fromAlertTesterOneMinuteOhlcConfirmed,
        const bool fromD1Ema200Required = false,
        const ENUM_TIMEFRAMES fromH1D1AlignmentStartTimeFrame = PERIOD_CURRENT,
        const ElliotDirectionAlignmentRule fromH1D1AlignmentRule =
            ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES
    ) {
        this.destroy();

        this.marketContext = fromMarketContext;
        this.isTester = Util::isStrategyTester();
        this.h1M5IndependentModeEnabled =
            fromH1M5IndependentModeEnabled;
        this.m15AlignmentGroupsEnabled =
            this.marketContext.timeFrame == PERIOD_M15
            && fromAlignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200;
        this.testerHistoryWarmUpEnabled =
            fromTesterHistoryWarmUpEnabled && this.isTester;
        this.updateTimeFrame = PERIOD_M5;

        if (this.isTester
                && PeriodSeconds(this.marketContext.timeFrame)
                    > PeriodSeconds(PERIOD_M5)) {
            this.updateTimeFrame = this.marketContext.timeFrame;
        }

        this.lastProcessedBarTime = 0;
        this.lastTesterWarmUpCheckBarTime = 0;
        this.testerWarmUpCheckCount = 0;
        this.lastAnalysisWarmUpProgress = -1;
        this.pendingRetryCount = 0;
        this.maxPendingRetryCount = 3;
        this.hasPendingAnalysis = false;
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        this.alignmentDecision = new ElliotDirectionAlignmentDecision(
            fromAlignmentStartTimeFrame,
            fromAlignmentRule,
            fromD1Ema200Required
        );

        if (this.alignmentDecision == NULL) {
            this.logger.error(__FUNCTION__, "failed to create alignment decision");
            this.destroy();

            return INIT_FAILED;
        }

        if (this.marketContext.timeFrame == PERIOD_H1) {
            this.alignmentDecision.setH1D1Condition(
                fromH1D1AlignmentStartTimeFrame,
                fromH1D1AlignmentRule
            );
        }

        ENUM_TIMEFRAMES alignmentTimeFrames[];

        if (!this.alignmentDecision.buildTargetTimeFrames(
            this.marketContext.timeFrame,
            alignmentTimeFrames
        )) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "failed to build alignment timeframe range start=%s current=%s",
                    TimeUtil::convertTimeFrameToString(
                        fromAlignmentStartTimeFrame
                    ),
                    this.marketContext.timeFrameLabel
                )
            );
            this.destroy();

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.h1M5IndependentModeEnabled) {
            if (this.marketContext.timeFrame != PERIOD_M5) {
                this.logger.error(
                    __FUNCTION__,
                    "H1/M5 independent mode requires M5 market context"
                );
                this.destroy();

                return INIT_PARAMETERS_INCORRECT;
            }

            this.h1AlignmentDecision =
                new ElliotDirectionAlignmentDecision(
                    fromH1AlignmentStartTimeFrame,
                    fromH1AlignmentRule
                );

            if (this.h1AlignmentDecision == NULL) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to create H1 alignment decision"
                );
                this.destroy();

                return INIT_FAILED;
            }

            this.h1AlignmentDecision.setH1D1Condition(
                fromH1D1AlignmentStartTimeFrame,
                fromH1D1AlignmentRule
            );

            ENUM_TIMEFRAMES h1AlignmentTimeFrames[];

            if (!this.h1AlignmentDecision.buildTargetTimeFrames(
                PERIOD_H1,
                h1AlignmentTimeFrames
            )) {
                this.logger.error(
                    __FUNCTION__,
                    StringFormat(
                        "failed to build H1 alignment timeframe range start=%s",
                        TimeUtil::convertTimeFrameToString(
                            fromH1AlignmentStartTimeFrame
                        )
                    )
                );
                this.destroy();

                return INIT_PARAMETERS_INCORRECT;
            }
        }

        if (!ElliotTimeFrameRange::build(
            PERIOD_MN1,
            this.marketContext.timeFrame,
            this.analysisTimeFrames
        )) {
            this.logger.error(
                __FUNCTION__,
                "failed to build MN1 analysis timeframe range"
            );
            this.destroy();

            return INIT_PARAMETERS_INCORRECT;
        }

        this.buildHistoryWarmUpTimeFrames();

        this.symbolNameInfoAll = new SymbolNameInfoAll();

        if (this.symbolNameInfoAll == NULL) {
            this.logger.error(__FUNCTION__, "failed to create symbol list");
            this.destroy();

            return INIT_FAILED;
        }

        this.symbolNameInfoAll.setAll();

        if (fromAlertConfig.mtf3In3AlertDatabaseEnabled
                && !this.resolveTargetSymbols()) {
            this.logger.error(
                __FUNCTION__,
                "failed to resolve all-symbol alert targets"
            );
            this.destroy();

            return INIT_FAILED;
        }

        if (this.getTargetSymbolCount() == 0) {
            this.logger.error(__FUNCTION__, "target symbol list is empty");
            this.destroy();

            return INIT_FAILED;
        }

        this.warmUpTargetSymbols(this.historyWarmUpTimeFrames);

        this.oscillatorHandleManager =
            new OscillatorHandleManager(this.marketContext.timeFrame);

        if (this.oscillatorHandleManager == NULL) {
            this.logger.error(__FUNCTION__, "failed to create handle manager");
            this.destroy();

            return INIT_FAILED;
        }

        if (!this.oscillatorHandleManager.setSymbolNameInfoAll(
            this.symbolNameInfoAll
        )) {
            this.logger.error(__FUNCTION__, "failed to configure handle pools");
            this.destroy();

            return INIT_FAILED;
        }

        this.oscillatorHandleManager.setTimeframesFromMn1ToAll();

        if (fromAlertConfig.mtf3In3AlertDatabaseEnabled) {
            this.alertAllController = new Mtf3In3AlertAllController();

            if (this.alertAllController == NULL) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to create all-symbol alert controller"
                );
                this.destroy();

                return INIT_FAILED;
            }

            int alertInitializeResult =
                this.alertAllController.initialize(
                    this.marketContext,
                    fromAlertConfig,
                    this.symbolNameInfoAll,
                    fromAlertTesterStartTime,
                    fromAlertTesterEvaluationStartTime,
                    fromAlertTesterSaveStartTime,
                    fromAlertTesterExpectedLastH1BarTime,
                    fromAlertTesterMinimumWarmUpH1Bars,
                    fromAlertTesterOneMinuteOhlcConfirmed
                );

            if (alertInitializeResult != INIT_SUCCEEDED) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to initialize all-symbol alert controller"
                );
                this.destroy();

                return alertInitializeResult;
            }

        }

        int drawerInstanceIndex = 0;

        if (this.h1M5IndependentModeEnabled) {
            drawerInstanceIndex = 1;
        }

        this.drawer = new DrawAlignedElliotAllList(
            0,
            drawerInstanceIndex,
            fromSortType
        );

        if (this.drawer == NULL) {
            this.logger.error(__FUNCTION__, "failed to create list drawer");
            this.destroy();

            return INIT_FAILED;
        }

        if (this.h1M5IndependentModeEnabled) {
            this.h1Drawer = new DrawAlignedElliotAllList(
                0,
                0,
                ELLIOT_LIST_SORT_H1_D1_ENTRY
            );

            if (this.h1Drawer == NULL) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to create H1 list drawer"
                );
                this.destroy();

                return INIT_FAILED;
            }

            this.h1Drawer.setMinimumPanelWidth(900);
            this.h1Drawer.setSectionTitle("H1 ENVIRONMENT");
            this.h1Drawer.setEntryLegendEnabled(false);
            this.h1Drawer.setH1RunnerUpEnabled(false);
            this.drawer.setMinimumPanelWidth(900);
            this.drawer.setSectionTitle("M5 INDEPENDENT");
            this.drawer.setEntryLegendEnabled(false);
        }

        if (this.m15AlignmentGroupsEnabled) {
            this.drawer.setM15AlignmentGroup(m15ElliotAlignmentAll);

            for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
                this.m15Drawers[i] = new DrawAlignedElliotAllList(
                    0,
                    i + 1,
                    fromSortType
                );

                if (this.m15Drawers[i] == NULL) {
                    this.logger.error(
                        __FUNCTION__,
                        "failed to create M15 alignment group drawer"
                    );
                    this.destroy();

                    return INIT_FAILED;
                }

                this.m15Drawers[i].setM15AlignmentGroup(
                    (M15ElliotAlignmentGroup)(i + 1),
                    false
                );
            }
        }

        if (!this.isTester) {
            this.timerEnabled = EventSetTimer(this.retrySeconds);

            if (!this.timerEnabled) {
                this.logger.error(
                    __FUNCTION__,
                    StringFormat(
                        "EventSetTimer failed seconds=%d error=%d",
                        this.retrySeconds,
                        GetLastError()
                    )
                );
            }
        }

        this.initialized = true;
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return INIT_SUCCEEDED;
    }

    /**
     * OnCalculateイベントを処理する。
     *
     * @param fromRatesTotal 全バー数
     * @return 次回計算用の処理済みバー数
     */
    int onCalculate(const int fromRatesTotal) {
        if (!this.initialized) {
            return fromRatesTotal;
        }

        this.execute(this.isTester);

        return fromRatesTotal;
    }

    /**
     * OnTimerイベントでM5新規バー確認と分析失敗時の再試行を行う。
     */
    void onTimer() {
        if (!this.initialized || this.isTester) {
            return;
        }

        this.execute(true);
    }

private:
    enum AnalysisWarmUpBarCount {
        /** MN1のEMA60現在値と前値を取得するための必要本数。 */
        monthlyAnalysisWarmUpBars = 61,
        /** W1以下のEMA200最大shiftに安全余裕を加えた必要本数。 */
        standardAnalysisWarmUpBars = 206
    };

    /** 一覧基準の市場コンテキスト。 */
    MarketContext marketContext;

    /** 全対象シンボル一覧。 */
    SymbolNameInfoAll *symbolNameInfoAll;

    /** 対象シンボル別オシレーターハンドル管理。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /** 指定開始足から表示足までの方向一致判定。 */
    ElliotDirectionAlignmentDecision *alignmentDecision;

    /** 独立2段表示で使用するH1方向一致判定。 */
    ElliotDirectionAlignmentDecision *h1AlignmentDecision;

    /** BUY、SELL別一覧描画。 */
    DrawAlignedElliotAllList *drawer;

    /** 独立2段表示で使用するH1一覧描画。 */
    DrawAlignedElliotAllList *h1Drawer;

    /** M15の全一致以外の3分類で使用する追加一覧描画。 */
    DrawAlignedElliotAllList *m15Drawers[3];

    /** 28通貨MTF_3in3 Alert判定制御。 */
    Mtf3In3AlertAllController *alertAllController;

    /** ロガー。 */
    Logger logger;

    /** 初期化済みの場合true。 */
    bool initialized;

    /** 分析実行中の場合true。 */
    bool executing;

    /** 初回描画前の旧パネル除去を試行済みの場合true。 */
    bool initialPanelCleanupAttempted;

    /** 再試行用タイマーを開始した場合true。 */
    bool timerEnabled;

    /** ストラテジーテスターの場合true。 */
    bool isTester;

    /** テスター履歴ウォームアップゲートを使用する場合true。 */
    bool testerHistoryWarmUpEnabled;

    /** 分析未完了の対象が存在する場合true。 */
    bool hasPendingAnalysis;

    /** H1・M5を独立した上下2段で表示する場合true。 */
    bool h1M5IndependentModeEnabled;

    /** M15を方向一致状態別の4段で表示する場合true。 */
    bool m15AlignmentGroupsEnabled;

    /** 分析更新の基準時間足。ライブではM5。 */
    ENUM_TIMEFRAMES updateTimeFrame;

    /** 最後に分析した更新基準足のバー時刻。 */
    datetime lastProcessedBarTime;

    /** 最後にテスター履歴本数を確認した更新基準足のバー時刻。 */
    datetime lastTesterWarmUpCheckBarTime;

    /** テスター履歴を確認した更新基準足の本数。 */
    int testerWarmUpCheckCount;

    /** 最後に通知したテスター分析履歴の進捗率。 */
    int lastAnalysisWarmUpProgress;

    /** MN1から一覧基準足までの分析対象時間足。 */
    ENUM_TIMEFRAMES analysisTimeFrames[];

    /** 価格系列を取得要求する安全な参照順の時間足。 */
    ENUM_TIMEFRAMES historyWarmUpTimeFrames[];

    /** 現在バーで実行した分析再試行回数。 */
    int pendingRetryCount;

    /** 1バー内の最大分析再試行回数。 */
    int maxPendingRetryCount;

    /** 分析再試行タイマー秒数。 */
    int retrySeconds;

    /** 通常チャートの再試行結果と重複出力の管理。 */
    ZigZagElliotListRetryDiagnostics retryDiagnostics;

    /**
     * 時間足ごとのテスター分析開始に必要な価格バー数を取得する。
     *
     * @param fromTimeFrame 判定対象の時間足
     * @return 分析開始に必要な価格バー数
     */
    int getRequiredAnalysisBars(ENUM_TIMEFRAMES fromTimeFrame) {
        if (fromTimeFrame == PERIOD_MN1) {
            return monthlyAnalysisWarmUpBars;
        }

        return standardAnalysisWarmUpBars;
    }

    /**
     * 価格系列を取得要求する時間足順を構築する。
     *
     * Open Pricesテスターでは一覧基準足を最初に参照し、そこから
     * 上位足へ進める。その他の実行では既存の分析順を維持する。
     */
    void buildHistoryWarmUpTimeFrames() {
        int total = ArraySize(this.analysisTimeFrames);
        ArrayResize(this.historyWarmUpTimeFrames, total);

        for (int i = 0; i < total; i++) {
            if (this.testerHistoryWarmUpEnabled) {
                this.historyWarmUpTimeFrames[i] =
                    this.analysisTimeFrames[total - i - 1];
            } else {
                this.historyWarmUpTimeFrames[i] =
                    this.analysisTimeFrames[i];
            }
        }
    }

    /**
     * 全対象シンボルのテスター分析履歴が準備済みか判定する。
     *
     * 価格系列を同期した後、全シンボル・全分析時間足のうち最も低い
     * 達成率を進捗率として、変化した場合だけINFOへ出力する。
     * インジケーターハンドルの計算完了は既存CopyBuffer再試行へ委ねる。
     *
     * @param fromCurrentBarTime 現在の更新基準足バー時刻
     * @return 全対象シンボルの価格履歴が十分な場合true
     */
    bool isTesterAnalysisHistoryReady(datetime fromCurrentBarTime) {
        if (!this.testerHistoryWarmUpEnabled) {
            return true;
        }

        if (this.lastAnalysisWarmUpProgress == 100) {
            return true;
        }

        if (this.lastTesterWarmUpCheckBarTime == fromCurrentBarTime) {
            return false;
        }

        if (this.symbolNameInfoAll == NULL
                || ArraySize(this.analysisTimeFrames) == 0
                || ArraySize(this.historyWarmUpTimeFrames)
                    != ArraySize(this.analysisTimeFrames)) {
            return false;
        }

        this.testerWarmUpCheckCount++;
        bool heartbeatRequired =
            this.testerWarmUpCheckCount % 30 == 0;

        bool isSeriesReady = true;
        string firstPendingSymbol = "";
        ENUM_TIMEFRAMES firstPendingTimeFrame = PERIOD_CURRENT;
        int symbolTotal = this.symbolNameInfoAll.size();
        int warmUpTimeFrameTotal =
            ArraySize(this.historyWarmUpTimeFrames);
        int synchronizedSeries = 0;
        int synchronizationSeriesTotal = 0;

        for (int i = 0; i < symbolTotal; i++) {
            SymbolNameInfo *info =
                this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            ENUM_TIMEFRAMES pendingTimeFrames[];
            ArrayResize(pendingTimeFrames, 0);

            for (int j = 0; j < warmUpTimeFrameTotal; j++) {
                ENUM_TIMEFRAMES timeFrame =
                    this.historyWarmUpTimeFrames[j];
                synchronizationSeriesTotal++;

                if (WarmUpSeriesUtil::isSeriesSynchronized(
                    info.symbolName,
                    timeFrame
                )) {
                    synchronizedSeries++;
                    continue;
                }

                isSeriesReady = false;
                int pendingTotal = ArraySize(pendingTimeFrames);
                ArrayResize(pendingTimeFrames, pendingTotal + 1);
                pendingTimeFrames[pendingTotal] = timeFrame;

                if (firstPendingSymbol == "") {
                    firstPendingSymbol = info.symbolName;
                    firstPendingTimeFrame = timeFrame;
                }
            }

            if (ArraySize(pendingTimeFrames) > 0) {
                MarketContext symbolContext(
                    info.symbolName,
                    this.marketContext.timeFrame
                );
                WarmUpSeriesUtil::warmUp(
                    symbolContext,
                    pendingTimeFrames,
                    500
                );
            }
        }

        if (!isSeriesReady) {
            this.lastTesterWarmUpCheckBarTime = fromCurrentBarTime;

            if (this.lastAnalysisWarmUpProgress != -2
                    || heartbeatRequired) {
                this.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history synchronization is in progress. simulatedTime=%s synchronizedSeries=%d/%d firstPending=%s,%s",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        synchronizedSeries,
                        synchronizationSeriesTotal,
                        firstPendingSymbol,
                        TimeUtil::convertTimeFrameToString(
                            firstPendingTimeFrame
                        )
                    )
                );
                this.lastAnalysisWarmUpProgress = -2;
            }

            return false;
        }

        bool isReady = true;
        int overallProgress = 100;
        int totalSeries = 0;
        int readySeries = 0;
        string bottleneckSymbol = "";
        ENUM_TIMEFRAMES bottleneckTimeFrame = PERIOD_CURRENT;
        int bottleneckProgressBars = 0;
        int bottleneckAvailableBars = 0;
        int bottleneckRequiredBars = 1;

        for (int i = 0; i < symbolTotal; i++) {
            SymbolNameInfo *info =
                this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            for (int j = 0; j < warmUpTimeFrameTotal; j++) {
                ENUM_TIMEFRAMES timeFrame =
                    this.historyWarmUpTimeFrames[j];
                int requiredBars = this.getRequiredAnalysisBars(timeFrame);
                int availableBars = Bars(info.symbolName, timeFrame);
                int progressBars = availableBars;

                if (progressBars < 0) {
                    progressBars = 0;
                }

                if (progressBars > requiredBars) {
                    progressBars = requiredBars;
                }

                int timeFrameProgress = progressBars * 100 / requiredBars;
                totalSeries++;

                if (availableBars >= requiredBars) {
                    readySeries++;
                } else {
                    isReady = false;
                }

                if (bottleneckSymbol == ""
                        || (long)progressBars * bottleneckRequiredBars
                            < (long)bottleneckProgressBars * requiredBars) {
                    bottleneckSymbol = info.symbolName;
                    bottleneckTimeFrame = timeFrame;
                    bottleneckProgressBars = progressBars;
                    bottleneckAvailableBars = availableBars;
                    bottleneckRequiredBars = requiredBars;
                }

                if (timeFrameProgress < overallProgress) {
                    overallProgress = timeFrameProgress;
                }
            }
        }

        if (totalSeries == 0) {
            return false;
        }

        this.lastTesterWarmUpCheckBarTime = fromCurrentBarTime;

        if (overallProgress != this.lastAnalysisWarmUpProgress
                || heartbeatRequired) {
            if (isReady) {
                this.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history warm-up completed. simulatedTime=%s progress=100%% readySeries=%d/%d",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        readySeries,
                        totalSeries
                    )
                );
            } else {
                this.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history warm-up progress. simulatedTime=%s progress=%d%% readySeries=%d/%d bottleneck=%s,%s bars=%d/%d",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        overallProgress,
                        readySeries,
                        totalSeries,
                        bottleneckSymbol,
                        TimeUtil::convertTimeFrameToString(
                            bottleneckTimeFrame
                        ),
                        bottleneckAvailableBars,
                        bottleneckRequiredBars
                    )
                );
            }

            this.lastAnalysisWarmUpProgress = overallProgress;
        }

        return isReady;
    }

    /**
     * 更新基準足の新規バーまたは未完了時に全対象通貨を分析する。
     *
     * @param fromAllowPendingRetry 同一更新基準足の未完了分析を再試行する場合true
     */
    void execute(bool fromAllowPendingRetry) {
        if (!this.initialized || this.executing) {
            return;
        }

        if (this.alertAllController != NULL
                && this.alertAllController.hasFatalError()) {
            TesterStop();

            return;
        }

        datetime currentBarTime = iTime(
            this.marketContext.symbolName,
            this.updateTimeFrame,
            0
        );

        if (currentBarTime == 0) {
            return;
        }

        bool isNewBar = currentBarTime != this.lastProcessedBarTime;

        if (!isNewBar) {
            if (!fromAllowPendingRetry
                    || !this.hasPendingAnalysis
                    || this.pendingRetryCount >= this.maxPendingRetryCount) {
                return;
            }

            this.pendingRetryCount++;
        } else {
            this.pendingRetryCount = 0;
        }

        if (!this.isTesterAnalysisHistoryReady(currentBarTime)) {
            if (this.alertAllController != NULL) {
                this.alertAllController.handleUnavailableAnalysis(
                    currentBarTime,
                    "all-symbol analysis history is not ready"
                );
                this.lastProcessedBarTime = currentBarTime;
                this.hasPendingAnalysis = false;

                if (this.alertAllController.hasFatalError()) {
                    TesterStop();
                }
            }

            return;
        }

        if (this.alertAllController != NULL) {
            Mtf3In3AlertAllAnchorStatus evaluationWindowStatus =
                this.alertAllController.prepareEvaluationWindow(
                    currentBarTime
                );

            if (evaluationWindowStatus
                    == MTF3_IN3_ALERT_ALL_ANCHOR_SKIPPED) {
                this.lastProcessedBarTime = currentBarTime;
                this.hasPendingAnalysis = false;

                return;
            }

            if (evaluationWindowStatus
                    == MTF3_IN3_ALERT_ALL_ANCHOR_FATAL) {
                this.lastProcessedBarTime = currentBarTime;
                this.hasPendingAnalysis = false;
                TesterStop();

                return;
            }
        }

        Mtf3In3AlertAllAnchorStatus alertAnchorStatus =
            MTF3_IN3_ALERT_ALL_ANCHOR_READY;

        if (this.alertAllController != NULL) {
            alertAnchorStatus = this.alertAllController.prepareAnchor(
                currentBarTime
            );

            if (alertAnchorStatus
                    != MTF3_IN3_ALERT_ALL_ANCHOR_READY
                    && alertAnchorStatus
                        != MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED) {
                if (this.alertAllController.hasFatalError()) {
                    this.lastProcessedBarTime = currentBarTime;
                    this.hasPendingAnalysis = false;
                    TesterStop();
                } else {
                    this.hasPendingAnalysis = true;
                }

                return;
            }
        }

        this.executing = true;
        ElliotAllList *elliotAllList = new ElliotAllList(
            this.marketContext.timeFrame,
            false
        );

        if (elliotAllList == NULL) {
            this.logger.error(__FUNCTION__, "failed to create ElliotAllList");

            if (this.alertAllController != NULL) {
                this.alertAllController.handleUnavailableAnalysis(
                    currentBarTime,
                    "failed to create all-symbol List batch"
                );
                this.lastProcessedBarTime = currentBarTime;
                this.hasPendingAnalysis = false;

                if (this.alertAllController.hasFatalError()) {
                    TesterStop();
                }
            } else {
                this.hasPendingAnalysis = true;
            }

            this.logRetryOutcome(currentBarTime, NULL);
            this.executing = false;

            return;
        }

        elliotAllList.setAnalysisStartTimeFrame(PERIOD_MN1);

        elliotAllList.setList(
            this.oscillatorHandleManager,
            this.symbolNameInfoAll
        );

        bool listAnalysisPending =
            this.containsPendingAnalysis(elliotAllList);

        if (this.alertAllController != NULL) {
            this.hasPendingAnalysis = false;

            if (listAnalysisPending) {
                Mtf3In3AlertAllAnchorStatus unavailableStatus =
                    this.alertAllController.handlePendingAnalysis(
                    currentBarTime,
                    "List analysis prerequisites are incomplete"
                );

                if (unavailableStatus
                        == MTF3_IN3_ALERT_ALL_ANCHOR_PENDING) {
                    this.hasPendingAnalysis = true;
                }
            } else if (alertAnchorStatus
                    != MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED) {
                bool alertAnalysisCompleted =
                    this.alertAllController.execute(
                    elliotAllList,
                    currentBarTime
                );

                if (!alertAnalysisCompleted
                        && !this.alertAllController.hasFatalError()) {
                    this.hasPendingAnalysis = true;
                }
            }

            if (this.alertAllController.hasFatalError()
                    || this.alertAllController.isCollectionCompleted()) {
                TesterStop();
            }
        } else {
            this.hasPendingAnalysis = listAnalysisPending;
        }

        // 複数パネルの再描画要求を、一覧全体の描画終了時にまとめて反映する。
        DrawChartRedrawBatch redrawBatch;
        this.cleanupOrphanedPanelObjects();

        int m5PanelYDistance = 12;

        if (this.h1M5IndependentModeEnabled) {
            if (this.h1Drawer != NULL) {
                this.h1Drawer.setUpdateSchedule(
                    this.updateTimeFrame,
                    currentBarTime
                );
            }

            bool h1DrawSucceeded = this.h1Drawer != NULL
                && this.h1AlignmentDecision != NULL
                && this.h1Drawer.draw(
                    elliotAllList,
                    this.h1AlignmentDecision,
                    PERIOD_H1,
                    this.alignmentDecision,
                    PERIOD_M5
                );

            if (!h1DrawSucceeded) {
                this.logger.error(
                    __FUNCTION__,
                    "failed to draw independent H1 Elliot list"
                );

                if (this.alertAllController == NULL) {
                    this.hasPendingAnalysis = true;
                }
            } else {
                m5PanelYDistance += this.h1Drawer.getRenderedHeight() + 8;
            }

            this.drawer.setYDistance(m5PanelYDistance);
        }

        ElliotDirectionAlignmentDecision *overlapDecision = NULL;
        ENUM_TIMEFRAMES overlapTimeFrame = PERIOD_CURRENT;

        if (this.h1M5IndependentModeEnabled) {
            overlapDecision = this.h1AlignmentDecision;
            overlapTimeFrame = PERIOD_H1;
        }

        this.drawer.setUpdateSchedule(this.updateTimeFrame, currentBarTime);

        if (this.m15AlignmentGroupsEnabled) {
            this.drawer.setYDistance(12);
        }

        if (!this.drawer.draw(
            elliotAllList,
            this.alignmentDecision,
            this.marketContext.timeFrame,
            overlapDecision,
            overlapTimeFrame
        )) {
            this.logger.error(__FUNCTION__, "failed to draw aligned Elliot list");

            if (this.alertAllController == NULL) {
                this.hasPendingAnalysis = true;
            }
        }

        if (this.m15AlignmentGroupsEnabled) {
            int groupPanelYDistance =
                12 + this.drawer.getRenderedHeight() + 8;

            for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
                this.m15Drawers[i].setYDistance(groupPanelYDistance);
                this.m15Drawers[i].setUpdateSchedule(
                    this.updateTimeFrame,
                    currentBarTime
                );

                if (!this.m15Drawers[i].draw(
                    elliotAllList,
                    this.alignmentDecision,
                    PERIOD_M15
                )) {
                    this.logger.error(
                        __FUNCTION__,
                        "failed to draw M15 alignment group="
                            + IntegerToString(i + 1)
                    );

                    if (this.alertAllController == NULL) {
                        this.hasPendingAnalysis = true;
                    }
                }

                groupPanelYDistance +=
                    this.m15Drawers[i].getRenderedHeight() + 8;
            }
        }

        redrawBatch.finish();
        this.logRetryOutcome(currentBarTime, elliotAllList);
        delete elliotAllList;

        this.lastProcessedBarTime = currentBarTime;
        this.executing = false;
    }

    /**
     * 初回描画前にチャートへ保存された旧インスタンスの一覧を除去する。
     *
     * 同じ一覧が複数稼働している場合や指標の列挙に失敗した場合は、
     * 他インスタンスの描画を保護するため除去しない。
     */
    void cleanupOrphanedPanelObjects() {
        if (this.initialPanelCleanupAttempted) {
            return;
        }

        this.initialPanelCleanupAttempted = true;
        ResetLastError();
        int indicatorCount = ChartIndicatorsTotal(0, 0);

        if (GetLastError() != 0 || indicatorCount < 1) {
            return;
        }

        int listIndicatorCount = 0;

        for (int i = 0; i < indicatorCount; i++) {
            ResetLastError();
            string indicatorName = ChartIndicatorName(0, 0, i);

            if (GetLastError() != 0 || indicatorName == "") {
                return;
            }

            if (StringFind(indicatorName, "ZigZag Elliott List ALL ") == 0
                    || indicatorName == "ZigZagElliotList") {
                listIndicatorCount++;
            }
        }

        if (listIndicatorCount != 1) {
            return;
        }

        ResetLastError();
        ObjectsDeleteAll(0, Constant::PREFIX_FIXED + "ZzElList_", 0, -1);
        int cleanupError = GetLastError();

        if (cleanupError != 0) {
            this.logger.error(
                __FUNCTION__,
                "failed to remove orphaned Elliot list panels error="
                    + IntegerToString(cleanupError)
            );
        }
    }

    /**
     * 対象シンボル数を取得する。
     *
     * @return isTargetがtrueのシンボル数
     */
    int getTargetSymbolCount() {
        if (this.symbolNameInfoAll == NULL) {
            return 0;
        }

        int count = 0;
        int total = this.symbolNameInfoAll.size();

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info = this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info != NULL && info.isTarget) {
                count++;
            }
        }

        return count;
    }

    /**
     * 28通貨の正規名をブローカーの実シンボル名へ解決する。
     *
     * @return 全28通貨を解決できた場合true
     */
    bool resolveTargetSymbols() {
        if (this.symbolNameInfoAll == NULL
                || this.symbolNameInfoAll.size() != 28) {
            return false;
        }

        for (int i = 0; i < this.symbolNameInfoAll.size(); i++) {
            SymbolNameInfo *info =
                this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                return false;
            }

            string resolvedSymbolName =
                this.resolveSymbolName(info.symbolName);

            if (resolvedSymbolName == "") {
                this.logger.error(
                    __FUNCTION__,
                    "failed to resolve symbol=" + info.symbolName
                );

                return false;
            }

            info.symbolName = resolvedSymbolName;
        }

        return true;
    }

    /**
     * 正規通貨ペア名に対応する実シンボル名を取得する。
     *
     * @param fromCanonicalSymbolName 6文字の正規通貨ペア名
     * @return 解決した実シンボル名。存在しない場合は空文字
     */
    string resolveSymbolName(const string fromCanonicalSymbolName) {
        bool isCustom = false;

        if (SymbolExist(fromCanonicalSymbolName, isCustom)
                && SymbolSelect(fromCanonicalSymbolName, true)) {
            return fromCanonicalSymbolName;
        }

        string expectedBase = StringSubstr(
            fromCanonicalSymbolName,
            0,
            3
        );
        string expectedProfit = StringSubstr(
            fromCanonicalSymbolName,
            3,
            3
        );
        string resolvedSymbolName = "";
        int resolvedLength = 0;
        int total = SymbolsTotal(false);

        for (int i = 0; i < total; i++) {
            string candidate = SymbolName(i, false);

            if (candidate == ""
                    || StringFind(candidate, fromCanonicalSymbolName) < 0
                    || !SymbolSelect(candidate, true)
                    || SymbolInfoString(candidate, SYMBOL_CURRENCY_BASE)
                        != expectedBase
                    || SymbolInfoString(candidate, SYMBOL_CURRENCY_PROFIT)
                        != expectedProfit) {
                continue;
            }

            int candidateLength = StringLen(candidate);

            if (resolvedSymbolName == ""
                    || candidateLength < resolvedLength) {
                resolvedSymbolName = candidate;
                resolvedLength = candidateLength;
            }
        }

        return resolvedSymbolName;
    }

    /**
     * 対象シンボルの価格系列を非同期取得対象へ登録する。
     *
     * @param fromTimeFrames MN1から表示足までの対象時間足一覧
     */
    void warmUpTargetSymbols(const ENUM_TIMEFRAMES &fromTimeFrames[]) {
        int total = this.symbolNameInfoAll.size();

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info = this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            if (!SymbolSelect(info.symbolName, true)) {
                this.logger.error(
                    __FUNCTION__,
                    StringFormat(
                        "SymbolSelect failed symbol=%s error=%d",
                        info.symbolName,
                        GetLastError()
                    )
                );
            }

            MarketContext symbolContext(
                info.symbolName,
                this.marketContext.timeFrame
            );
            WarmUpSeriesUtil::warmUp(
                symbolContext,
                fromTimeFrames,
                500
            );
        }
    }

    /**
     * 一致判定に必要な分析結果が欠けた対象があるか判定する。
     *
     * @param fromElliotAllList 複数シンボル分析結果
     * @return 分析未完了の対象が存在する場合true
     */
    bool containsPendingAnalysis(ElliotAllList *fromElliotAllList) {
        if (fromElliotAllList == NULL) {
            return true;
        }

        int total = fromElliotAllList.elliotAllList.Total();

        if (total != fromElliotAllList.targetCount) {
            return true;
        }

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(i);

            if (this.alignmentDecision == NULL
                    || !this.alignmentDecision.isReady(
                elliotAll,
                this.marketContext.timeFrame
            )) {
                return true;
            }

            if (this.h1M5IndependentModeEnabled
                    && (this.h1AlignmentDecision == NULL
                        || !this.h1AlignmentDecision.isReady(
                            elliotAll,
                            PERIOD_H1
                        ))) {
                return true;
            }
        }

        return false;
    }

    /**
     * 通常チャートの再試行結果だけを出力する。
     */
    void logRetryOutcome(const datetime fromBarTime, ElliotAllList *fromList) {
        if (this.isTester) {
            return;
        }

        string details = "";
        if (this.hasPendingAnalysis) {
            details = this.buildPendingAnalysisDetails(fromList);
        }

        string message = this.retryDiagnostics.record(fromBarTime, this.pendingRetryCount,
            this.maxPendingRetryCount, this.hasPendingAnalysis, details);
        if (message == "") {
            return;
        }

        message += " updateTimeFrame=" + TimeUtil::convertTimeFrameToString(this.updateTimeFrame);
        if (this.hasPendingAnalysis) {
            this.logger.error(__FUNCTION__, message);
        } else {
            this.logger.info(__FUNCTION__, message);
        }
    }

    /**
     * 未完了時だけ通貨を列挙し、分析待ちと描画失敗を区別する。
     * 欠落した分析オブジェクトの通貨名は推測せず件数で記録する。
     */
    string buildPendingAnalysisDetails(ElliotAllList *fromList) {
        if (fromList == NULL) {
            return "reason=BATCH_ALLOCATION symbols=UNKNOWN";
        }

        string symbols = "";
        int total = fromList.elliotAllList.Total();
        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromList.elliotAllList.At(i);
            bool ready = this.alignmentDecision != NULL
                && this.alignmentDecision.isReady(elliotAll, this.marketContext.timeFrame);
            if (this.h1M5IndependentModeEnabled) {
                ready = ready && this.h1AlignmentDecision != NULL
                    && this.h1AlignmentDecision.isReady(elliotAll, PERIOD_H1);
            }

            if (!ready) {
                if (symbols != "") {
                    symbols += ",";
                }

                if (elliotAll == NULL) {
                    symbols += "UNKNOWN";
                } else {
                    symbols += elliotAll.marketContext.symbolName;
                }
            }
        }

        string reason = "ANALYSIS";
        if (symbols == "" && total == fromList.targetCount) {
            reason = "DRAW";
        }

        if (symbols == "") {
            symbols = "--";
        }

        return "reason=" + reason + " symbols=" + symbols
            + " analyzed=" + IntegerToString(total)
            + "/" + IntegerToString(fromList.targetCount);
    }

    /**
     * 保持している描画、判定、ハンドル、シンボル一覧を解放する。
     */
    void destroy() {
        if (this.timerEnabled) {
            EventKillTimer();
            this.timerEnabled = false;
        }

        if (this.drawer != NULL) {
            this.drawer.clear();
            delete this.drawer;
            this.drawer = NULL;
        }

        if (this.h1Drawer != NULL) {
            this.h1Drawer.clear();
            delete this.h1Drawer;
            this.h1Drawer = NULL;
        }

        for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
            if (this.m15Drawers[i] != NULL) {
                this.m15Drawers[i].clear();
                delete this.m15Drawers[i];
                this.m15Drawers[i] = NULL;
            }
        }

        if (this.alertAllController != NULL) {
            delete this.alertAllController;
            this.alertAllController = NULL;
        }

        if (this.alignmentDecision != NULL) {
            delete this.alignmentDecision;
            this.alignmentDecision = NULL;
        }

        if (this.h1AlignmentDecision != NULL) {
            delete this.h1AlignmentDecision;
            this.h1AlignmentDecision = NULL;
        }

        if (this.oscillatorHandleManager != NULL) {
            delete this.oscillatorHandleManager;
            this.oscillatorHandleManager = NULL;
        }

        if (this.symbolNameInfoAll != NULL) {
            delete this.symbolNameInfoAll;
            this.symbolNameInfoAll = NULL;
        }

        this.initialized = false;
        this.executing = false;
        this.initialPanelCleanupAttempted = false;
        this.testerHistoryWarmUpEnabled = false;
        this.hasPendingAnalysis = false;
        this.h1M5IndependentModeEnabled = false;
        this.m15AlignmentGroupsEnabled = false;
        this.updateTimeFrame = PERIOD_M5;
        this.lastProcessedBarTime = 0;
        this.lastTesterWarmUpCheckBarTime = 0;
        this.testerWarmUpCheckCount = 0;
        this.lastAnalysisWarmUpProgress = -1;
        this.pendingRetryCount = 0;
        this.maxPendingRetryCount = 3;
        this.retryDiagnostics.reset();
        ArrayResize(this.analysisTimeFrames, 0);
        ArrayResize(this.historyWarmUpTimeFrames, 0);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIST_CONTROLLER_MQH
