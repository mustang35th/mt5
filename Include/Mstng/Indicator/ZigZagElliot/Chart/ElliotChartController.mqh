//+------------------------------------------------------------------+
//|                                        ElliotChartController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\SlowOperationTimingStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Draw.mqh>
#include <Mstng\Draw\Info\BidAskDrawTiming.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Summary\DrawElliotButtons.mqh>
#include <Mstng\Draw\Wave\ElliotDrawOptions.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotAuxiliaryDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartDisplaySettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartViewState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartWaveSelection.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotEntryBackground.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotVerticalFitController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ElliotPanelDisplayState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAuxiliaryTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotChartTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetailScope.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * ZigZagElliotのチャート描画、補助表示、操作ボタンおよび上下FITを管理するクラス。
 */
class ElliotChartController : public ElliotAuxiliaryTiming {
public:
    /**
     * 表示状態と保持ポインタを初期化する。
     */
    ElliotChartController() {
        this.buttons.reset();
        this.panelDisplay.reset();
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
        if (!this.auxiliary.initialize(this.marketContext, fromOscillatorHandlePool, this.displaySettings.infoRightDistance)
                || !this.verticalFit.initialize(this.displaySettings.elliotHigherTimeFrameDisplayCount)) {
            return false;
        }

        this.displaySettings.initializeButtons(this.buttons, this.panelDisplay, this.verticalFit.isEnabled());
        this.draw.setBidAskTimerChecks(!Util::isStrategyTester());
        this.chartTiming.initializeProcessingTimeDraw(this.displaySettings.infoRightDistance);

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
            this.verticalFit.invalidateRates();
        }

        this.auxiliary.updateOnCalculate(GetPointer(this), fromTimerMode, fromPrevCalculated,
            fromRatesTotal, fromCurrentBarTime);
    }

    /**
     * OnTimerで更新する補助表示を処理する。
     * 同じ画面の日本時間軸は再利用し、残り時間は毎回更新する。
     * 上位足だけの履歴更新も拾うため、60秒ごとに時間軸を強制確認する。
     *
     * @param fromTimerMode タイマー実行の場合true
     * @param fromDeferAuxiliary 日本時間軸と残り時間を次の通常更新に回す場合true。
     */
    void updateOnTimer(bool fromTimerMode, const bool fromDeferAuxiliary = false) {
        this.entryBackground.expire();
        this.auxiliary.updateOnTimer(GetPointer(this), fromTimerMode, fromDeferAuxiliary);
        if (!fromDeferAuxiliary && this.draw.isBidAskCheckDue()) {
            this.drawBidAsk(true);
        }
    }

    /**
     * BidおよびAskを描画する。
     */
    void drawBidAsk(const bool fromTimerCheck = false) {
        BidAskDrawTiming *timing = this.chartTiming.beginBidAskTiming();
        this.draw.drawBidAsk(this.marketContext, timing, fromTimerCheck);
        this.chartTiming.completeBidAskTiming(timing);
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
        this.chartTiming.beginProcessingTimeUpdateBatch();
    }

    /**
     * イベント内で保持した集計を反映し、前回の描画失敗も再試行する。
     */
    void endProcessingTimeUpdateBatch(const bool fromDeferLabels = false) {
        this.chartTiming.endProcessingTimeUpdateBatch(fromDeferLabels);
    }

    /**
     * 通常チャートの遅延計測を開始する。テスターでは時刻を取得しない。
     *
     * @return 計測開始マイクロ秒。無効時は0
     */
    ulong startSlowOperation() {
        return this.chartTiming.startSlowOperation();
    }

    /**
     * 遅延計測を終了し、しきい値以上の区間だけ保持する。
     *
     * @param fromStage 計測区間
     * @param fromStartMicroseconds 同じイベント内で取得した開始時刻
     */
    void completeSlowOperation(SlowOperationTimingStage fromStage, ulong fromStartMicroseconds) {
        this.chartTiming.completeSlowOperation(fromStage, fromStartMicroseconds);
    }

    /**
     * 既存計測を使い、失敗・待機を含む遅い区間を記録する。
     *
     * @param fromStage 計測区間
     * @param fromElapsedMicroseconds 区間の経過マイクロ秒
     */
    void recordSlowOperation(SlowOperationTimingStage fromStage, ulong fromElapsedMicroseconds) {
        this.chartTiming.recordSlowOperation(fromStage, fromElapsedMicroseconds);
    }

    /**
     * 保持した遅延を最大60秒に1回出力する。出力自身の遅延は次回分に残す。
     * ログ生成・出力を計測し、完了時刻から次回の出力間隔を数える。
     */
    void flushSlowOperationDiagnostics() {
        this.chartTiming.flushSlowOperationDiagnostics(this.logger, __FUNCTION__);
    }

    /**
     * 保存アラート表示用の計測を開始する。
     */
    AlertDisplayTiming *beginAlertDisplayTiming() {
        return this.chartTiming.beginAlertDisplayTiming();
    }

    /**
     * 保存アラート表示の総時間と内訳を確定する。
     */
    void completeAlertDisplayTiming(AlertDisplayTiming *fromTiming) {
        this.chartTiming.completeAlertDisplayTiming(fromTiming);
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
        this.chartTiming.recordProcessingTime(fromIndex, fromElapsedMicroseconds, fromSucceeded, fromState);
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
     * 判定時の波動を借用し、次の描画から補正結果を使う。
     */
    void beginCorrection(ElliotAll *fromOriginal, ElliotAll *fromCorrected, const string fromLabel) {
        this.waveSelection.begin(fromOriginal, fromCorrected, fromLabel);
        this.invalidateWaveSelection();
    }

    /**
     * 補正表示の有効期限を判定するために対象足を返す。
     */
    datetime correctionBarTime() const { return this.waveSelection.getBarTime(); }

    /**
     * 次の判定前に表示参照を解除する。
     */
    void clearCorrection() {
        this.waveSelection.clear();
        this.invalidateWaveSelection();
    }

    /**
     * 比較ボタンの操作と自動復帰を上下FITにも反映する。
     */
    bool selectOriginalWaves(const bool fromOriginal, ElliotAll *fromLive) {
        if (fromLive == NULL || !this.waveSelection.selectOriginal(fromOriginal)) {
            return false;
        }

        this.invalidateWaveSelection();
        this.drawAll(fromLive);

        return true;
    }

    /**
     * 分析結果に合わせて上下FITを更新し、チャート全体を描画する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromReused 処理済み足の分析結果を再利用した場合true
     */
    void drawAll(ElliotAll *fromElliotAll, const bool fromReused = false) {
        WaveDrawSource source = waveSourceAnalysis;
        if (fromReused || this.waveSelection.getBarTime() != 0) {
            source = waveSourceReuse;
        }

        this.redraw(fromElliotAll, source, fromReused);
    }

    /**
     * 遅延復帰時の分析に限り、波動の定期照合と補助描画を待機中に回す。
     */
    void setRecoveryDrawing(const bool fromDelayed) {
        this.draw.setRecoveryDrawing(fromDelayed);
    }

    /**
     * 表示範囲変更時に上下FITと描画を更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromDeferRedraw 同じタイマーの分析に波動描画を任せる場合true。
     * @return 表示変更による再描画が必要だった場合true。保留分を含む。
     */
    bool onChartChange(ElliotAll *fromElliotAll, const bool fromDeferRedraw = false) {
        if (DrawChartActivity::deferWaveDraw()) {
            return false;
        }

        ElliotChartViewState view;
        bool horizontalChanged;
        {
            ElliotUpdateDetailScope timing(detailChangeView);
            horizontalChanged = view.captureChange(this.marketContext.symbolName, this.marketContext.timeFrame,
                this.lastHorizontalView);
        }

        bool verticalChanged;
        {
            ElliotUpdateDetailScope timing(detailChangeFit);
            verticalChanged = this.verticalFit.updateView(this.waveSelection.resolve(fromElliotAll));
        }

        DrawSyncTiming::recordViewChange(view.valid, horizontalChanged, verticalChanged);
        if (!horizontalChanged && !verticalChanged) {
            DrawWorkload::recordViewSame();

            return false;
        }

        DrawWorkload::recordViewMoved();

        if (horizontalChanged) {
            ElliotUpdateDetailScope timing(detailChangeHorizontal);
            this.updateHorizontalView(view);
        }

        if (!fromDeferRedraw) {
            ElliotUpdateDetailScope timing(detailChangeWaves);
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
        this.panelDisplay.setPanel(fromPanel);
        this.syncElliotPanelState();
    }

    /**
     * パネル内の開閉・展開操作を、既存チャートボタンへ反映する。
     */
    void syncElliotPanelState() {
        this.panelDisplay.syncButtons(this.buttons);
    }

    /**
     * 右側情報欄の幅ボタンを識別する。
     */
    bool isInfoWidthButton(const string fromName) {
        return fromName == this.buttons.getInfoWidthButtonName();
    }

    /**
     * ビジュアルテスターではオブジェクトのクリック通知の代わりに押下状態を読む。
     */
    bool isInfoWidthPressed() {
        return MQLInfoInteger(MQL_VISUAL_MODE)
            && ObjectGetInteger(0, this.buttons.getInfoWidthButtonName(), OBJPROP_STATE) != 0;
    }

    /**
     * 切替時の作り直しによる遅延削除通知では、既にあるボタンを再生成しない。
     */
    void restoreInfoWidthButton(const string fromName) {
        if (this.isInfoWidthButton(fromName) && ObjectFind(0, fromName) < 0) {
            this.buttons.createInfoWidthButton(this.displaySettings.infoRightDistance);
            DrawChartRedrawBatch::request();
        }
    }

    /**
     * 余白と各操作状態を保ち、分析済みの波動を新しい情報欄の幅に合わせて描画する。
     */
    void toggleInfoWidth(ElliotAll *fromLive) {
        this.displaySettings.toggleInfoWidth(this.logger);
        int distance = this.displaySettings.infoRightDistance;
        this.draw.setInfoRightDistance(distance, true);
        this.chartTiming.repositionProcessingTime(distance);
        this.auxiliary.repositionInfo(distance);
        this.displaySettings.initializeButtons(this.buttons, this.panelDisplay, this.verticalFit.isEnabled());

        if (fromLive != NULL && fromLive.isAnalysisSucceeded) {
            this.redraw(fromLive);
        } else {
            this.drawBidAsk();
        }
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
        if (fromObjectName == this.buttons.getWaveRedrawButtonName()) {
            this.buttons.releaseWaveRedrawButton();
            if (fromElliotAll == NULL || !fromElliotAll.isAnalysisSucceeded) {
                return false;
            }

            this.draw.resetWaveDrawing();
            this.redraw(fromElliotAll);

            return true;
        }

        if (fromObjectName == this.buttons.getElliotVerticalFitButtonName()) {
            return this.syncVerticalFitButtonState(fromElliotAll);
        }

        if (!this.panelDisplay.onButtonClick(fromObjectName, this.buttons)) {
            return false;
        }

        this.redraw(fromElliotAll);

        return true;
    }

    /**
     * タイマー待機中に上下FITを更新する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return 全体を再描画した場合true
     */
    bool updateIdle(ElliotAll *fromElliotAll) {
        if (DrawChartActivity::deferIdleFit()) {
            return false;
        }

        ulong started = GetMicrosecondCount();
        bool changed = this.verticalFit.updateIdle(this.waveSelection.resolve(fromElliotAll), this.buttons, this.logger);
        DrawWorkload::recordStatus(statusFitUs, statusFitMaxUs, GetMicrosecondCount() - started);
        WaveDrawSource source = waveSourceChart;
        if (!changed && !this.draw.resumeDrawing(fromElliotAll, source)) {
            return false;
        }

        started = GetMicrosecondCount();
        this.redraw(fromElliotAll, source);
        DrawWorkload::recordStatus(statusRedrawUs, statusRedrawMaxUs, GetMicrosecondCount() - started);

        return true;
    }

    /**
     * ボタン状態をElliott上下FITへ反映する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return 全体を再描画した場合true
     */
    bool syncVerticalFitButtonState(ElliotAll *fromElliotAll) {
        if (!this.verticalFit.syncVerticalFitButtonState(this.waveSelection.resolve(fromElliotAll), this.buttons, this.logger)) {
            return false;
        }

        this.redraw(fromElliotAll);

        return true;
    }

    /**
     * 表示オブジェクト、補助表示および上下FITを解放する。
     */
    void destroy() {
        this.waveSelection.clear();
        this.buttons.reset();
        this.panelDisplay.reset();
        this.entryBackground.destroy();
        this.chartTiming.resetDiagnostics();
        this.draw.clearInfoLabels();
        this.draw.clearRoundLines();
        this.chartTiming.clearProcessingTime();

        this.auxiliary.destroy();
        this.verticalFit.destroy();
        this.buttons.clear();
        ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        this.draw.clearZigZagLines();
        this.draw.clearWaveObjects();
        this.draw.clearBidAskLabels();
    }

    /**
     * 日本時間軸の削除通知を次回の更新へ反映する。
     */
    void noticeAxisDeletion(const string fromName) {
        this.auxiliary.noticeAxisDeletion(fromName);
    }

    /**
     * 処理時間ラベルの削除を通知する。
     */
    void noticeTimingDeletion(const string fromName) {
        this.chartTiming.noticeTimingDeletion(fromName);
    }

    /**
     * 削除イベントを受け取った波動・ZigZag線を次の描画時に優先照合する。
     */
    void noticeWaveDeletion(const string fromObjectName) {
        this.draw.noticeWaveDeletion(fromObjectName);
    }

    /**
     * 手動編集した波動要素を次回の描画で復元する。
     */
    void invalidateWaveObject(const string fromName) {
        this.draw.invalidateWaveObject(fromName);
    }

private:
    /** 判定足だけ有効な補正波動と比較表示の選択。 */
    ElliotChartWaveSelection waveSelection;

    /** 情報欄と波動描画の共通設定。 */
    ElliotChartDisplaySettings displaySettings;

    /** チャートの処理時間表示と遅延診断。 */
    ElliotChartTiming chartTiming;

    /** 波動パネルと通常表の表示切り替え。 */
    ElliotPanelDisplayState panelDisplay;

    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** ロガー。 */
    Logger logger;

    /** M1・M5共通の判定背景と同一足の確定状態。 */
    ElliotEntryBackground entryBackground;

    /** 全体描画。 */
    Draw draw;

    /** 波動ラベルを最後に配置した横方向の表示条件。 */
    ElliotChartViewState lastHorizontalView;

    /** GMMA・EMA200・日本時間軸の補助表示。 */
    ElliotAuxiliaryDisplayController auxiliary;

    /** Elliott上下FIT。 */
    ElliotVerticalFitController verticalFit;

    /** 操作ボタンの描画と差分キャッシュ。 */
    DrawElliotButtons buttons;

    /**
     * チャートの表示条件、M1・M5背景、情報欄の余白と親波表示を初期化する。
     */
    void initializeDisplaySettings(MarketContext &fromMarketContext, const int fromElliotHigherTimeFrameDisplayCount,
            const int fromInfoRightDistance, const bool fromParentInfoVisible,
            const ElliotParentDisplayRange fromParentDisplayRange) {
        bool isTester = Util::isStrategyTester();
        this.chartTiming.setEnabled(!isTester);
        this.marketContext = fromMarketContext;
        bool backgroundEnabled = ElliotEntryBackground::supportsChart(this.marketContext.timeFrame, isTester);
        this.entryBackground.initialize(this.marketContext.symbolName, backgroundEnabled, this.marketContext.timeFrame);

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        this.displaySettings.initialize(fromElliotHigherTimeFrameDisplayCount, fromInfoRightDistance,
            fromParentInfoVisible, fromParentDisplayRange);
        this.draw.setInfoRightDistance(this.displaySettings.infoRightDistance);
        this.lastHorizontalView.valid = false;
    }

    /**
     * 変更を確認した表示条件でEMAラベルを再配置し、次回比較用の正常値を確定する。
     */
    void updateHorizontalView(const ElliotChartViewState &fromView) {
        this.auxiliary.refreshEmaLabels();
        this.lastHorizontalView = fromView;
    }

    /**
     * 表示元が変わった場合にだけラベル・線・上下FITの再利用を解除する。
     */
    void invalidateWaveSelection() {
        this.draw.clearLabelPositions();
        this.verticalFit.invalidateRates();
    }

    /**
     * 背面では要求だけを残す。前面復帰時は成功結果を使い、座標や上下FITの再利用を解除する。
     */
    bool prepareWaveDraw(ElliotAll *fromLive, WaveDrawSource &toSource, bool &toReused) {
        if (fromLive == NULL || DrawChartActivity::deferWaveDraw()) {
            return false;
        }

        if (!DrawChartActivity::needsWaves()) {
            return true;
        }

        if (!fromLive.isAnalysisSucceeded) {
            return false;
        }

        toSource = waveSourceAnalysis;
        toReused = false;

        return true;
    }

    /**
     * 分析後の全体描画とチャート操作による再描画を同じ区間で計測する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromSource チャート操作、通常分析、分析再利用、照合済みの復元のいずれか
     * @param fromAnalysisReused 価格と履歴を照合して通常分析を再利用した場合true。補正表示とは区別する。
     */
    void redraw(ElliotAll *fromElliotAll, const WaveDrawSource fromSource = waveSourceChart,
            const bool fromAnalysisReused = false) {
        WaveDrawSource source = fromSource;
        bool reused = fromAnalysisReused;
        if (!this.prepareWaveDraw(fromElliotAll, source, reused)) {
            return;
        }

        ElliotAll *waves = this.waveSelection.resolve(fromElliotAll);
        bool afterAnalysis = source == waveSourceAnalysis || source == waveSourceReuse;
        WaveDrawTiming *timing = this.chartTiming.beginWaveDrawTiming(afterAnalysis);
        if (afterAnalysis) {
            this.verticalFit.updateAfterAnalysis(waves, this.buttons, this.logger, reused);
            WaveDrawTiming::mark(timing, waveDrawFit);
        }

        ElliotDrawOptions options;
        this.displaySettings.buildDrawOptions(options, this.panelDisplay,
            this.verticalFit.isLabelClampEnabled(), this.entryBackground.isEnabled());
        this.draw.drawAll(fromElliotAll, options, timing, source, waves, this.waveSelection.status(waves));

        ElliotChartViewState view;
        if (view.captureChange(this.marketContext.symbolName, this.marketContext.timeFrame, this.lastHorizontalView)) {
            this.updateHorizontalView(view);
        }

        WaveDrawTiming::mark(timing, waveDrawView);
        this.chartTiming.completeWaveDrawTiming(timing);
        DrawChartActivity::wavesDrawn(this.draw.isWaveDrawComplete());
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CHART_CONTROLLER_MQH
