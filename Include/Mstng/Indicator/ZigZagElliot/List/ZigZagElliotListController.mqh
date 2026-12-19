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
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotTargetSymbolResolver.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListHistory.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListPanels.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListRetry.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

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
        this.alertAllController = NULL;
        this.initialized = false;
        this.executing = false;
        this.initialPanelCleanupAttempted = false;
        this.timerEnabled = false;
        this.isTester = false;
        this.h1M5IndependentModeEnabled = false;
        this.m15AlignmentGroupsEnabled = false;
        this.updateTimeFrame = PERIOD_M5;
        this.retrySeconds = 2;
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
        this.updateTimeFrame = PERIOD_M5;

        if (this.isTester
                && PeriodSeconds(this.marketContext.timeFrame)
                    > PeriodSeconds(PERIOD_M5)) {
            this.updateTimeFrame = this.marketContext.timeFrame;
        }

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        int decisionResult = this.initializeDecisions(
            fromAlignmentStartTimeFrame, fromAlignmentRule, fromD1Ema200Required,
            fromH1AlignmentStartTimeFrame, fromH1AlignmentRule,
            fromH1D1AlignmentStartTimeFrame, fromH1D1AlignmentRule
        );
        if (decisionResult != INIT_SUCCEEDED) {
            this.destroy();

            return decisionResult;
        }

        if (!this.history.initialize(this.marketContext.timeFrame, fromTesterHistoryWarmUpEnabled && this.isTester)) {
            this.logger.error(
                __FUNCTION__,
                "failed to build MN1 analysis timeframe range"
            );
            this.destroy();

            return INIT_PARAMETERS_INCORRECT;
        }

        this.symbolNameInfoAll = new SymbolNameInfoAll();

        if (this.symbolNameInfoAll == NULL) {
            this.logger.error(__FUNCTION__, "failed to create symbol list");
            this.destroy();

            return INIT_FAILED;
        }

        this.symbolNameInfoAll.setAll();

        if (fromAlertConfig.mtf3In3AlertDatabaseEnabled
                && !ElliotTargetSymbolResolver::resolveTargetSymbols(this.symbolNameInfoAll, this.logger)) {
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

        this.history.warmUpTargetSymbols(this.symbolNameInfoAll, this.logger);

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

        if (!this.panels.initialize(fromSortType, this.h1M5IndependentModeEnabled,
                this.m15AlignmentGroupsEnabled, this.logger)) {
            this.destroy();

            return INIT_FAILED;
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

        this.retry.initialize(this.marketContext, this.logger, this.isTester, this.updateTimeFrame,
            this.alignmentDecision, this.h1AlignmentDecision, this.h1M5IndependentModeEnabled);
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
    /** 更新基準足の分析待ちと再試行の管理。 */
    ZigZagElliotListRetry retry;

    /** 対象銘柄の履歴準備状態。 */
    ZigZagElliotListHistory history;

    /** 表示モードに合わせて生成した一覧パネル。 */
    ZigZagElliotListPanels panels;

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

    /** H1・M5を独立した上下2段で表示する場合true。 */
    bool h1M5IndependentModeEnabled;

    /** M15を方向一致状態別の4段で表示する場合true。 */
    bool m15AlignmentGroupsEnabled;

    /** 分析更新の基準時間足。ライブではM5。 */
    ENUM_TIMEFRAMES updateTimeFrame;

    /** 分析再試行タイマー秒数。 */
    int retrySeconds;

    /**
     * 表示足と独立H1に対応する判定条件を作成し、対象時間足を検証する。
     */
    int initializeDecisions(
        const ENUM_TIMEFRAMES fromAlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromAlignmentRule,
        const bool fromD1Ema200Required,
        const ENUM_TIMEFRAMES fromH1AlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromH1AlignmentRule,
        const ENUM_TIMEFRAMES fromH1D1AlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromH1D1AlignmentRule
    ) {
        this.alignmentDecision = new ElliotDirectionAlignmentDecision(
            fromAlignmentStartTimeFrame,
            fromAlignmentRule,
            fromD1Ema200Required
        );

        if (this.alignmentDecision == NULL) {
            this.logger.error(__FUNCTION__, "failed to create alignment decision");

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

            return INIT_PARAMETERS_INCORRECT;
        }

        if (this.h1M5IndependentModeEnabled) {
            if (this.marketContext.timeFrame != PERIOD_M5) {
                this.logger.error(
                    __FUNCTION__,
                    "H1/M5 independent mode requires M5 market context"
                );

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

                return INIT_PARAMETERS_INCORRECT;
            }
        }

        return INIT_SUCCEEDED;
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

        if (!this.retry.begin(currentBarTime, fromAllowPendingRetry)) {
            return;
        }

        if (!this.history.isTesterAnalysisHistoryReady(currentBarTime, this.symbolNameInfoAll, this.logger)) {
            if (this.alertAllController != NULL) {
                this.alertAllController.handleUnavailableAnalysis(
                    currentBarTime,
                    "all-symbol analysis history is not ready"
                );
                this.retry.skip(currentBarTime);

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
                this.retry.skip(currentBarTime);

                return;
            }

            if (evaluationWindowStatus
                    == MTF3_IN3_ALERT_ALL_ANCHOR_FATAL) {
                this.retry.skip(currentBarTime);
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
                    this.retry.skip(currentBarTime);
                    TesterStop();
                } else {
                    this.retry.hasPendingAnalysis = true;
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
                this.retry.skip(currentBarTime);

                if (this.alertAllController.hasFatalError()) {
                    TesterStop();
                }
            } else {
                this.retry.hasPendingAnalysis = true;
            }

            this.retry.logRetryOutcome(currentBarTime, NULL);
            this.executing = false;

            return;
        }

        elliotAllList.setAnalysisStartTimeFrame(PERIOD_MN1);

        elliotAllList.setList(
            this.oscillatorHandleManager,
            this.symbolNameInfoAll
        );

        bool listAnalysisPending =
            this.retry.containsPendingAnalysis(elliotAllList);

        if (this.alertAllController != NULL) {
            this.retry.hasPendingAnalysis = false;

            if (listAnalysisPending) {
                Mtf3In3AlertAllAnchorStatus unavailableStatus =
                    this.alertAllController.handlePendingAnalysis(
                    currentBarTime,
                    "List analysis prerequisites are incomplete"
                );

                if (unavailableStatus
                        == MTF3_IN3_ALERT_ALL_ANCHOR_PENDING) {
                    this.retry.hasPendingAnalysis = true;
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
                    this.retry.hasPendingAnalysis = true;
                }
            }

            if (this.alertAllController.hasFatalError()
                    || this.alertAllController.isCollectionCompleted()) {
                TesterStop();
            }
        } else {
            this.retry.hasPendingAnalysis = listAnalysisPending;
        }

        // 複数パネルの再描画要求を、一覧全体の描画終了時にまとめて反映する。
        DrawChartRedrawBatch redrawBatch;
        this.cleanupOrphanedPanelObjects();

        int m5PanelYDistance = 12;

        if (this.h1M5IndependentModeEnabled) {
            if (this.panels.h1Drawer != NULL) {
                this.panels.h1Drawer.setUpdateSchedule(
                    this.updateTimeFrame,
                    currentBarTime
                );
            }

            bool h1DrawSucceeded = this.panels.h1Drawer != NULL
                && this.h1AlignmentDecision != NULL
                && this.panels.h1Drawer.draw(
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
                    this.retry.hasPendingAnalysis = true;
                }
            } else {
                m5PanelYDistance += this.panels.h1Drawer.getRenderedHeight() + 8;
            }

            this.panels.drawer.setYDistance(m5PanelYDistance);
        }

        ElliotDirectionAlignmentDecision *overlapDecision = NULL;
        ENUM_TIMEFRAMES overlapTimeFrame = PERIOD_CURRENT;

        if (this.h1M5IndependentModeEnabled) {
            overlapDecision = this.h1AlignmentDecision;
            overlapTimeFrame = PERIOD_H1;
        }

        this.panels.drawer.setUpdateSchedule(this.updateTimeFrame, currentBarTime);

        if (this.m15AlignmentGroupsEnabled) {
            this.panels.drawer.setYDistance(12);
        }

        if (!this.panels.drawer.draw(
            elliotAllList,
            this.alignmentDecision,
            this.marketContext.timeFrame,
            overlapDecision,
            overlapTimeFrame
        )) {
            this.logger.error(__FUNCTION__, "failed to draw aligned Elliot list");

            if (this.alertAllController == NULL) {
                this.retry.hasPendingAnalysis = true;
            }
        }

        if (this.m15AlignmentGroupsEnabled) {
            int groupPanelYDistance =
                12 + this.panels.drawer.getRenderedHeight() + 8;

            for (int i = 0; i < ArraySize(this.panels.m15Drawers); i++) {
                this.panels.m15Drawers[i].setYDistance(groupPanelYDistance);
                this.panels.m15Drawers[i].setUpdateSchedule(
                    this.updateTimeFrame,
                    currentBarTime
                );

                if (!this.panels.m15Drawers[i].draw(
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
                        this.retry.hasPendingAnalysis = true;
                    }
                }

                groupPanelYDistance +=
                    this.panels.m15Drawers[i].getRenderedHeight() + 8;
            }
        }

        redrawBatch.finish();
        this.retry.logRetryOutcome(currentBarTime, elliotAllList);
        delete elliotAllList;

        this.retry.complete(currentBarTime);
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
     * 保持している描画、判定、ハンドル、シンボル一覧を解放する。
     */
    void destroy() {
        if (this.timerEnabled) {
            EventKillTimer();
            this.timerEnabled = false;
        }

        this.retry.reset();
        this.panels.destroy();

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
        this.h1M5IndependentModeEnabled = false;
        this.m15AlignmentGroupsEnabled = false;
        this.updateTimeFrame = PERIOD_M5;
        this.history.reset();
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIST_CONTROLLER_MQH
