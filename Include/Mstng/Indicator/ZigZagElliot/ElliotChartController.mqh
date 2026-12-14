//+------------------------------------------------------------------+
//|                                        ElliotChartController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\SlowOperationTimingStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Draw.mqh>
#include <Mstng\Draw\DrawElliotButtons.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\DrawProcessingTime.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\WaveDrawTiming.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\Ema200Indicator.mqh>
#include <Mstng\Indicator\GmmaIndicator.mqh>
#include <Mstng\Indicator\JapanTimeAxisView.mqh>
#include <Mstng\Indicator\ZigZagElliot\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotChartViewState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotEntryBackground.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotVerticalFitController.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * ZigZagElliotのチャート描画、補助表示、操作ボタンおよび上下FITを管理するクラス。
 */
class ElliotChartController {
public:
    /**
     * 表示状態と保持ポインタを初期化する。
     */
    ElliotChartController() {
        this.buttons.reset();
        this.slowTimingEnabled = false;
        this.gmmaIndicator = NULL;
        this.ema200Indicator = NULL;
        this.japanTimeAxisView = NULL;
        this.timeAxisFullUpdatePending = false;
        this.lastTimeAxisFullUpdateTick = 0;
        this.elliotHigherTimeFrameDisplayCount = 2;
        this.elliotParentInfoVisible = false;
        this.elliotParentDisplayRange = ELLIOT_PARENT_LATEST_POINT;
        this.elliotPanel = NULL;
        this.elliotInfoVisible = true;
        this.elliotInfoSimple = true;
        this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        this.lastHorizontalView.valid = false;
    }

    /**
     * 表示リソースを解放する。
     */
    ~ElliotChartController() {
        this.destroy();
    }

    /**
     * 補助表示、上下FITおよび操作ボタンを作成する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromOscillatorHandlePool オシレーターハンドルプール
     * @param fromElliotHigherTimeFrameDisplayCount 波動ラベルを表示する上位時間足数
     * @param fromInfoRightDistance 右側情報欄の右余白。
     * @param fromParentInfoVisible 現在足・上位足の副次波に各時間足の親波情報を添える場合true
     * @param fromParentDisplayRange 親情報を表示する波動の範囲
     * @return 初期化に成功した場合true
     */
    bool initialize(
        MarketContext &fromMarketContext,
        OscillatorHandlePool *fromOscillatorHandlePool,
        int fromElliotHigherTimeFrameDisplayCount = 2,
        int fromInfoRightDistance = 10,
        bool fromParentInfoVisible = false,
        ElliotParentDisplayRange fromParentDisplayRange = ELLIOT_PARENT_LATEST_POINT
    ) {
        this.destroy();

        if (fromOscillatorHandlePool == NULL) {
            return false;
        }

        this.initializeDisplaySettings(fromMarketContext, fromElliotHigherTimeFrameDisplayCount,
            fromInfoRightDistance, fromParentInfoVisible, fromParentDisplayRange);
        if (!this.initializeGmma(fromOscillatorHandlePool)
                || !this.initializeEma200(fromOscillatorHandlePool)
                || !this.initializeJapanTimeAxis()
                || !this.verticalFit.initialize(this.elliotHigherTimeFrameDisplayCount)) {
            return false;
        }

        this.initializeButtons();
        this.initializeProcessingTimeDraw();

        return true;
    }

    /**
     * OnCalculateで更新する補助表示を処理する。
     * 通常チャートの履歴再計算では、次のタイマーで日本時間軸を強制更新する。
     * EMA200は履歴再計算時に全バッファを初期化して再取得する。
     *
     * @param fromTimerMode タイマー実行の場合true
     * @param fromPrevCalculated OnCalculateの前回計算済みバー数
     * @param fromRatesTotal OnCalculateの全バー数。0の場合はGMMA側で取得する
     * @param fromCurrentBarTime OnCalculateの最新足時刻。0の場合は各表示側で取得する
     */
    void updateOnCalculate(bool fromTimerMode, int fromPrevCalculated = 0,
            int fromRatesTotal = 0, datetime fromCurrentBarTime = 0) {
        this.entryBackground.expire(fromCurrentBarTime);
        if (fromPrevCalculated == 0) {
            this.draw.clearLabelPositions();
        }

        if (fromTimerMode && fromPrevCalculated == 0) {
            this.timeAxisFullUpdatePending = true;
        }

        this.updateGmmaIndicator(fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);
        this.updateEma200Indicator(
            fromTimerMode, fromPrevCalculated == 0, fromCurrentBarTime);
    }

    /**
     * OnTimerで更新する補助表示を処理する。
     * 同じ画面の日本時間軸は再利用し、残り時間は毎回更新する。
     * 上位足だけの履歴更新も拾うため、60秒ごとに時間軸を強制確認する。
     *
     * @param fromTimerMode タイマー実行の場合true
     */
    void updateOnTimer(bool fromTimerMode) {
        this.entryBackground.expire();
        this.updateJapanTimeAxis();
        this.updateEma200Indicator(fromTimerMode);
    }

    /**
     * BidおよびAskを描画する。
     */
    void drawBidAsk() {
        ulong startMicroseconds = this.startSlowOperation();
        this.draw.drawBidAsk(this.marketContext);
        this.completeSlowOperation(stageBidAsk, startMicroseconds);
    }

    /**
     * 更新間隔・遅延の診断と成功からの経過を既存ラベルへ反映する。
     *
     * @param fromStats 更新間隔・遅延・試行結果の計測値
     * @param fromIntervalSeconds 設定された分析間隔秒
     * @param fromCurrentTick 経過秒の計算に使用する単調増加時刻
     */
    void updateTimingStatus(UpdateTimingStats &fromStats, int fromIntervalSeconds, ulong fromCurrentTick) {
        ulong startMicroseconds = this.startSlowOperation();
        this.draw.updateTimingStatus(fromStats, fromIntervalSeconds, fromCurrentTick);
        this.completeSlowOperation(stageLabels, startMicroseconds);
    }

    /**
     * イベント内の処理時間ラベル更新をまとめる。
     */
    void beginProcessingTimeUpdateBatch() {
        this.processingTimeDraw.beginUpdateBatch();
    }

    /**
     * イベント内で保持した集計を反映し、前回の描画失敗も再試行する。
     */
    void endProcessingTimeUpdateBatch() {
        ulong startMicroseconds = this.startSlowOperation();
        this.processingTimeDraw.endUpdateBatch();
        this.completeSlowOperation(stageLabels, startMicroseconds);
    }

    /**
     * 通常チャートの遅延計測を開始する。テスターでは時刻を取得しない。
     *
     * @return 計測開始マイクロ秒。無効時は0
     */
    ulong startSlowOperation() {
        if (!this.slowTimingEnabled) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * 遅延計測を終了し、しきい値以上の区間だけ保持する。
     *
     * @param fromStage 計測区間
     * @param fromStartMicroseconds 同じイベント内で取得した開始時刻
     */
    void completeSlowOperation(SlowOperationTimingStage fromStage, ulong fromStartMicroseconds) {
        if (!this.slowTimingEnabled) {
            return;
        }

        this.slowOperationTimes.record(fromStage, GetMicrosecondCount() - fromStartMicroseconds);
    }

    /**
     * 既存計測を使い、失敗・待機を含む遅い区間を記録する。
     *
     * @param fromStage 計測区間
     * @param fromElapsedMicroseconds 区間の経過マイクロ秒
     */
    void recordSlowOperation(SlowOperationTimingStage fromStage, ulong fromElapsedMicroseconds) {
        if (!this.slowTimingEnabled) {
            return;
        }

        this.slowOperationTimes.record(fromStage, fromElapsedMicroseconds);
    }

    /**
     * 保持した遅延を最大60秒に1回出力する。出力自身の遅延は次回分に残す。
     * ログ生成・出力を計測し、完了時刻から次回の出力間隔を数える。
     */
    void flushSlowOperationDiagnostics() {
        if (!this.slowTimingEnabled) {
            return;
        }

        ulong currentTick = GetTickCount64();
        if (!this.slowOperationTimes.isLogDue(currentTick)) {
            return;
        }

        ulong startMicroseconds = GetMicrosecondCount();
        string message = this.slowOperationTimes.takeLog(currentTick);
        message += this.waveDrawTiming.takeLog();
        this.logger.info(__FUNCTION__, message);
        this.completeSlowOperation(stageLogOutput, startMicroseconds);
        this.slowOperationTimes.markLogCompleted(GetTickCount64());
    }

    /**
     * 処理時間を集計して表示内容を保持し、まとめ更新中はイベント終了時に反映する。
     *
     * @param fromIndex 更新処理・EMA200・GMMA・日本時間軸に対応する行番号
     * @param fromElapsedMicroseconds 今回の処理時間。単位はマイクロ秒
     * @param fromSucceeded 正常終了として集計する場合true
     * @param fromState 更新内容または再試行状態
     */
    void recordProcessingTime(const ProcessingTimeMetric fromIndex, ulong fromElapsedMicroseconds,
            bool fromSucceeded, string fromState) {
        if (fromIndex < 0 || fromIndex >= processingMetricCount) {
            return;
        }

        this.processingTimes[fromIndex].record(fromElapsedMicroseconds, fromSucceeded, fromState);
        this.processingTimeDraw.updateRow(fromIndex, this.processingTimes[fromIndex]);
    }

    /**
     * 通常版M1・M5でエントリー判定の背景を表示する場合true。
     */
    bool isEntryBackgroundEnabled() const {
        return this.entryBackground.isEnabled();
    }

    /**
     * アラートと同じ判定結果を現在のチャート足に反映する。
     */
    void updateEntryBackground(const datetime fromBarTime, const ElliotEntryBackgroundResult &fromResult) {
        this.entryBackground.update(fromBarTime, fromResult);
    }

    /**
     * M1専用の呼び出しではM5を対象外とする。
     */
    bool isM1EntryBackgroundEnabled() const {
        return this.marketContext.timeFrame == PERIOD_M1 && this.isEntryBackgroundEnabled();
    }

    /**
     * 採用したM1判定を現在足の背景へ反映する。成立色はその足が終わるまで保持する。
     *
     * @param fromBarTime 判定対象M1足の開始時刻。
     * @param fromIsBuy BUY方向の場合true。
     * @param fromIsPreparing ZigZag確定またはGMMA待ちの場合true。
     * @param fromIsEntry 新規ENTRYが成立した場合true。
     */
    void updateM1EntryBackground(const datetime fromBarTime, const bool fromIsBuy,
            const bool fromIsPreparing, const bool fromIsEntry) {
        if (!this.isM1EntryBackgroundEnabled()) {
            return;
        }

        ElliotEntryBackgroundResult result = {};
        result.isBuy = fromIsBuy;
        result.isPreparing = fromIsPreparing;
        result.isEntry = fromIsEntry;
        this.updateEntryBackground(fromBarTime, result);
    }

    /**
     * 分析結果に合わせて上下FITを更新し、チャート全体を描画する。
     *
     * @param fromElliotAll Elliott分析結果
     */
    void drawAll(ElliotAll *fromElliotAll) {
        this.redraw(fromElliotAll, true);
    }

    /**
     * 表示範囲変更時に上下FITと描画を更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromDeferRedraw 同じタイマーの分析に波動描画を任せる場合true。
     * @return 表示変更による再描画が必要だった場合true。保留分を含む。
     */
    bool onChartChange(ElliotAll *fromElliotAll, const bool fromDeferRedraw = false) {
        ElliotChartViewState view;
        bool horizontalChanged = view.capture(this.marketContext.symbolName, this.marketContext.timeFrame)
            && !view.matches(this.lastHorizontalView);
        bool verticalChanged = this.verticalFit.updateView(fromElliotAll);
        if (!horizontalChanged && !verticalChanged) {
            return false;
        }

        if (horizontalChanged) {
            this.updateHorizontalView(view);
        }

        if (!fromDeferRedraw) {
            this.redraw(fromElliotAll);
        }

        return true;
    }

    /**
     * 表示範囲の更新後に分析描画できなかった場合、保留した波動を前回の結果で描き直す。
     */
    void redrawDeferredWaves(ElliotAll *fromElliotAll) {
        this.redraw(fromElliotAll);
    }

    /**
     * 通常表に代えて使う共通パネルを接続する。所有権は受け取らない。
     */
    void setElliotPanel(DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL && this.elliotPanel != NULL) {
            this.elliotInfoVisible = this.elliotPanel.isVisible();
            this.elliotInfoSimple = !this.elliotPanel.isExpanded();
        }

        this.elliotPanel = fromPanel;
        this.syncElliotPanelState();
    }

    /**
     * パネル内の開閉・展開操作を、既存チャートボタンへ反映する。
     */
    void syncElliotPanelState() {
        if (this.elliotPanel == NULL) {
            return;
        }

        this.buttons.updateElliotInfoButton(this.isElliotInfoVisible());
        this.buttons.updateElliotInfoModeButton(this.isElliotInfoSimple());
    }

    /**
     * 操作ボタンのクリックを処理する。
     *
     * @param fromObjectName クリックされたオブジェクト名
     * @param fromElliotAll Elliott分析結果
     * @return 全体を再描画した場合true
     */
    bool onObjectClick(
        const string fromObjectName,
        ElliotAll *fromElliotAll
    ) {
        if (fromObjectName == this.buttons.getElliotVerticalFitButtonName()) {
            return this.syncVerticalFitButtonState(fromElliotAll);
        }

        if (fromObjectName == this.buttons.getElliotInfoModeButtonName()) {
            if (this.elliotPanel != NULL) {
                this.elliotPanel.setExpanded(!this.elliotPanel.isExpanded());
            } else {
                this.elliotInfoSimple = !this.elliotInfoSimple;
            }

            this.buttons.updateElliotInfoModeButton(this.isElliotInfoSimple());
            this.redraw(fromElliotAll);

            return true;
        }

        if (fromObjectName == this.buttons.getElliotInfoButtonName()) {
            if (this.elliotPanel != NULL) {
                this.elliotPanel.setVisible(!this.elliotPanel.isVisible());
            } else {
                this.elliotInfoVisible = !this.elliotInfoVisible;
            }

            this.buttons.updateElliotInfoButton(this.isElliotInfoVisible());
            this.redraw(fromElliotAll);

            return true;
        }

        return false;
    }

    /**
     * タイマー待機中に上下FITを更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return 全体を再描画した場合true
     */
    bool updateIdle(ElliotAll *fromElliotAll) {
        if (!this.verticalFit.updateIdle(fromElliotAll, this.buttons, this.logger)) {
            return false;
        }

        this.redraw(fromElliotAll);

        return true;
    }

    /**
     * ボタン状態をElliott上下FITへ反映する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return 全体を再描画した場合true
     */
    bool syncVerticalFitButtonState(ElliotAll *fromElliotAll) {
        if (!this.verticalFit.syncVerticalFitButtonState(fromElliotAll, this.buttons, this.logger)) {
            return false;
        }

        this.redraw(fromElliotAll);

        return true;
    }

    /**
     * 表示オブジェクト、補助表示および上下FITを解放する。
     */
    void destroy() {
        this.buttons.reset();
        this.elliotPanel = NULL;
        this.entryBackground.destroy();
        this.slowTimingEnabled = false;
        this.slowOperationTimes.reset();
        this.waveDrawTiming.reset();
        this.draw.clearInfoLabels();
        this.draw.clearRoundLines();
        this.processingTimeDraw.clear();

        for (int i = 0; i < processingMetricCount; i++) {
            this.processingTimes[i].reset();
        }

        if (this.gmmaIndicator != NULL) {
            this.gmmaIndicator.deinit();
            delete this.gmmaIndicator;
            this.gmmaIndicator = NULL;
        }

        if (this.ema200Indicator != NULL) {
            this.ema200Indicator.deinit();
            delete this.ema200Indicator;
            this.ema200Indicator = NULL;
        }

        if (this.japanTimeAxisView != NULL) {
            this.japanTimeAxisView.destroy();
            delete this.japanTimeAxisView;
            this.japanTimeAxisView = NULL;
        }

        this.timeAxisFullUpdatePending = false;
        this.lastTimeAxisFullUpdateTick = 0;

        this.verticalFit.destroy();
        this.buttons.clear();
        ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        this.draw.clearZigZagLines();
        this.draw.clearWaveObjects();
        this.draw.invalidateBidAskLabels();
    }

    /**
     * 手動編集した波動要素を次回の描画で復元する。
     */
    void invalidateWaveObject(const string fromName) {
        this.draw.invalidateWaveObject(fromName);
    }

private:
    /** 通常版が所有する共通パネル。 */
    DrawElliotPanel *elliotPanel;

    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** ロガー。 */
    Logger logger;

    /** 通常チャートで遅延診断を記録する場合true。 */
    bool slowTimingEnabled;

    /** M1・M5共通の判定背景と同一足の確定状態。 */
    ElliotEntryBackground entryBackground;

    /** 未出力の遅延件数・最大経過時間。 */
    SlowOperationTimingStats slowOperationTimes;

    /** 波動描画の今回分と、未出力の最大値に対応する内訳。 */
    WaveDrawTiming waveDrawTiming;

    /** 全体描画。 */
    Draw draw;

    /** 更新処理・EMA200・GMMA・日本時間軸の独立した処理時間集計。 */
    ProcessingTimeStats processingTimes[processingMetricCount];

    /** 時計の下の処理時間表示。 */
    DrawProcessingTime processingTimeDraw;

    /** 右側情報欄に共用するチャート右端からの余白。 */
    int infoRightDistance;

    /** 波動ラベルを最後に配置した横方向の表示条件。 */
    ElliotChartViewState lastHorizontalView;

    /** GMMA表示。 */
    GmmaIndicator *gmmaIndicator;

    /** EMA200表示。 */
    Ema200Indicator *ema200Indicator;

    /** 日本時間軸表示。 */
    JapanTimeAxisView *japanTimeAxisView;

    /** 通常チャートの履歴再計算後、日本時間軸の強制更新待ちの場合true。 */
    bool timeAxisFullUpdatePending;

    /** 日本時間軸の強制更新を最後に試行した経過ミリ秒。 */
    ulong lastTimeAxisFullUpdateTick;

    /** Elliott上下FIT。 */
    ElliotVerticalFitController verticalFit;

    /** 波動ラベルを表示する上位時間足数。 */
    int elliotHigherTimeFrameDisplayCount;

    /** 現在足・上位足の副次波に各時間足の親波情報を添える場合true。 */
    bool elliotParentInfoVisible;

    /** 親情報を表示する波動の範囲。 */
    ElliotParentDisplayRange elliotParentDisplayRange;

    /** 共通パネル未接続時の情報表の表示状態。 */
    bool elliotInfoVisible;

    /** 共通パネル未接続時の情報表の簡易表示状態。 */
    bool elliotInfoSimple;

    /** 操作ボタンの描画と差分キャッシュ。 */
    DrawElliotButtons buttons;

    /**
     * チャートの表示条件、M1・M5背景、情報欄の余白と親波表示を初期化する。
     */
    void initializeDisplaySettings(MarketContext &fromMarketContext, const int fromElliotHigherTimeFrameDisplayCount,
            const int fromInfoRightDistance, const bool fromParentInfoVisible,
            const ElliotParentDisplayRange fromParentDisplayRange) {
        bool isTester = Util::isStrategyTester();
        this.slowTimingEnabled = !isTester;
        this.marketContext = fromMarketContext;
        this.entryBackground.initialize(this.marketContext.symbolName,
            (this.marketContext.timeFrame == PERIOD_M1 || this.marketContext.timeFrame == PERIOD_M5)
            && MQLInfoString(MQL_PROGRAM_NAME) == "ZigZagElliot"
            && (!isTester || MQLInfoInteger(MQL_VISUAL_MODE)), this.marketContext.timeFrame);

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
        this.elliotHigherTimeFrameDisplayCount =
            fromElliotHigherTimeFrameDisplayCount;
        this.elliotInfoVisible = true;
        this.elliotInfoSimple = true;
        this.infoRightDistance = fromInfoRightDistance;
        if (this.infoRightDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()) {
            this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        }

        this.elliotParentInfoVisible = fromParentInfoVisible;
        this.elliotParentDisplayRange = fromParentDisplayRange;
        this.draw.setInfoRightDistance(this.infoRightDistance);
        this.lastHorizontalView.valid = false;
    }

    /**
     * 共有ハンドルを使用するGMMA表示を初期化する。
     */
    bool initializeGmma(OscillatorHandlePool *fromOscillatorHandlePool) {
        this.gmmaIndicator = new GmmaIndicator(this.marketContext);

        if (this.gmmaIndicator == NULL) {
            return false;
        }

        this.gmmaIndicator.init(fromOscillatorHandlePool);

        return true;
    }

    /**
     * EMA200表示を初期化し、右側の情報欄と重ならない幅を確保する。
     */
    bool initializeEma200(OscillatorHandlePool *fromOscillatorHandlePool) {
        this.ema200Indicator = new Ema200Indicator(this.marketContext);

        if (this.ema200Indicator == NULL) {
            return false;
        }

        this.ema200Indicator.init(fromOscillatorHandlePool);
        this.ema200Indicator.setReservedRightWidth(
            DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance) + 12
        );

        return true;
    }

    /**
     * 日本時間軸を作成し、次回の全体更新の基準時刻を記録する。
     */
    bool initializeJapanTimeAxis() {
        this.japanTimeAxisView =
            new JapanTimeAxisView(this.marketContext);

        if (this.japanTimeAxisView == NULL) {
            return false;
        }

        this.japanTimeAxisView.setRemainingXDistance(
            DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance)
        );
        this.japanTimeAxisView.create();
        this.timeAxisFullUpdatePending = false;
        this.lastTimeAxisFullUpdateTick = GetTickCount64();

        return true;
    }

    /**
     * 共通パネル接続中はパネル自身の表示状態を使う。
     */
    bool isElliotInfoVisible() {
        if (this.elliotPanel != NULL) {
            return this.elliotPanel.isVisible();
        }

        return this.elliotInfoVisible;
    }

    /**
     * 共通パネル接続中は詳細欄を閉じた状態を簡易表示とする。
     */
    bool isElliotInfoSimple() {
        if (this.elliotPanel != NULL) {
            return !this.elliotPanel.isExpanded();
        }

        return this.elliotInfoSimple;
    }

    /**
     * 表示設定と上下FITの初期状態を操作ボタンへ反映する。
     */
    void initializeButtons() {
        this.buttons.createElliotInfoButton(this.infoRightDistance, this.elliotInfoVisible);
        this.buttons.createElliotInfoModeButton(this.infoRightDistance, this.elliotInfoSimple);
        this.buttons.createElliotVerticalFitButton(
            this.infoRightDistance, this.verticalFit.isEnabled());
    }

    /**
     * 情報欄と同じ余白とフォントで処理時間表示を初期化する。
     */
    void initializeProcessingTimeDraw() {
        DrawProperties displayProperties;
        this.processingTimeDraw.initialize(
            DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance),
            displayProperties.elliotFontFace
        );
    }

    /**
     * 横方向の表示条件が変わった場合だけ、取得済みEMAの文字位置を更新する。
     * 通常の全描画と画面変更のどちらが先でも、ラベルの再配置を省略しない。
     *
     * @param fromView 今回の横方向の表示条件。
     */
    void updateHorizontalView(const ElliotChartViewState &fromView) {
        if (!fromView.valid || fromView.matches(this.lastHorizontalView)) {
            return;
        }

        if (this.ema200Indicator != NULL) {
            this.ema200Indicator.refreshLabels();
        }

        this.lastHorizontalView = fromView;
    }

    /**
     * 分析後の全体描画とチャート操作による再描画を同じ区間で計測する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromAnalysis 分析後に上下FITと初回調整を行う場合true
     */
    void redraw(ElliotAll *fromElliotAll, const bool fromAnalysis = false) {
        if (fromElliotAll == NULL) {
            return;
        }

        WaveDrawTiming *timing = NULL;
        if (this.slowTimingEnabled) {
            timing = GetPointer(this.waveDrawTiming);
            timing.begin(fromAnalysis);
        }

        if (fromAnalysis) {
            this.verticalFit.updateAfterAnalysis(fromElliotAll, this.buttons, this.logger);
            WaveDrawTiming::mark(timing, waveDrawFit);
        }

        this.draw.drawAll(
            fromElliotAll,
            this.elliotInfoVisible && this.elliotPanel == NULL,
            this.verticalFit.isLabelClampEnabled(),
            this.isElliotInfoSimple(),
            this.elliotHigherTimeFrameDisplayCount,
            !this.entryBackground.isEnabled(),
            this.elliotParentInfoVisible,
            this.elliotParentDisplayRange,
            timing
        );
        ElliotChartViewState view;
        if (view.capture(this.marketContext.symbolName, this.marketContext.timeFrame)) {
            this.updateHorizontalView(view);
        }

        WaveDrawTiming::mark(timing, waveDrawView);
        if (timing != NULL && this.slowOperationTimes.record(stageWaveDraw, timing.total())) {
            timing.keepPeak();
        }
    }

    /**
     * 実際に更新したEMA200・GMMAの結果を集計する。
     * 準備中の表示は維持し、それ以外の失敗は再試行として扱う。
     */
    void recordIndicatorUpdate(const ProcessingTimeMetric fromMetric, const ulong fromElapsedMicroseconds,
            const bool fromSucceeded, const string fromMode) {
        string updateMode = fromMode;
        if (!fromSucceeded && updateMode != "準備中") {
            updateMode = "再試行";
        }

        this.recordProcessingTime(fromMetric, fromElapsedMicroseconds, fromSucceeded, updateMode);
    }

    /**
     * 計算イベントでGMMAを更新し、実際に処理した場合だけ結果を集計する。
     */
    void updateGmmaIndicator(const int fromPrevCalculated, const int fromRatesTotal,
            const datetime fromCurrentBarTime) {
        if (this.gmmaIndicator != NULL) {
            ulong startMicroseconds = GetMicrosecondCount();
            bool isSucceeded = this.gmmaIndicator.update(
                fromPrevCalculated, fromRatesTotal, fromCurrentBarTime);
            ulong elapsedMicroseconds = GetMicrosecondCount() - startMicroseconds;
            this.recordSlowOperation(stageGmma, elapsedMicroseconds);
            if (this.gmmaIndicator.wasUpdatePerformed()) {
                this.recordIndicatorUpdate(processingGmma, elapsedMicroseconds, isSucceeded,
                    this.gmmaIndicator.getLastUpdateMode());
            }
        }
    }

    /**
     * 日本時間軸の定期確認と毎回の残り時間更新をまとめて計測する。
     */
    void updateJapanTimeAxis() {
        if (this.japanTimeAxisView != NULL) {
            const ulong fullUpdateIntervalMilliseconds = 60000;
            ulong currentTick = GetTickCount64();
            bool forceTimeAxisUpdate = this.timeAxisFullUpdatePending
                || AuxiliaryUpdateSchedule::isDue(currentTick, this.lastTimeAxisFullUpdateTick,
                    fullUpdateIntervalMilliseconds, ChartID(), 3, Util::isStrategyTester());

            ulong startMicroseconds = GetMicrosecondCount();
            this.japanTimeAxisView.updateTimeAxis(forceTimeAxisUpdate);
            this.japanTimeAxisView.updateRemainingTime();
            ulong elapsedMicroseconds = GetMicrosecondCount() - startMicroseconds;
            this.recordSlowOperation(stageJapanTimeAxis, elapsedMicroseconds);
            bool isSucceeded = this.japanTimeAxisView.isTimeAxisUpdateSucceeded()
                && this.japanTimeAxisView.isRemainingTimeUpdateSucceeded();
            string updateMode = this.japanTimeAxisView.getLastUpdateMode();
            if (!isSucceeded) {
                updateMode = "再試行";
            }

            this.recordProcessingTime(processingJapanTime, elapsedMicroseconds, isSucceeded, updateMode);

            if (forceTimeAxisUpdate) {
                // 取得・描画失敗後の再試行待ちはView側が保持する。
                this.timeAxisFullUpdatePending = false;
                this.lastTimeAxisFullUpdateTick = currentTick;
            }
        }
    }

    /**
     * EMA200表示を更新する。
     *
     * @param fromTimerMode タイマー実行の場合true
     * @param fromResetBuffers 履歴再計算に伴い全バッファを初期化する場合true
     * @param fromCurrentBarTime OnCalculateの最新足時刻。0の場合はEMA側で取得する
     */
    void updateEma200Indicator(bool fromTimerMode, bool fromResetBuffers = false,
            const datetime fromCurrentBarTime = 0) {
        if (this.ema200Indicator != NULL) {
            ulong startMicroseconds = GetMicrosecondCount();
            bool isSucceeded = this.ema200Indicator.update(
                fromTimerMode, fromResetBuffers, fromCurrentBarTime);
            ulong elapsedMicroseconds = GetMicrosecondCount() - startMicroseconds;
            this.recordSlowOperation(stageEma200, elapsedMicroseconds);
            if (this.ema200Indicator.wasUpdatePerformed()) {
                this.recordIndicatorUpdate(processingEma200, elapsedMicroseconds, isSucceeded,
                    this.ema200Indicator.getLastUpdateMode());
            }
        }
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH
