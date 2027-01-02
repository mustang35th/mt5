//+------------------------------------------------------------------+
//|                                       ElliotAnalysisExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH
#define MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ElliotNewBarExecutor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisBarState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisCompletion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotHistoryReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotIdleAnalysis.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotAnalysisDrawController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAnalysisDebugTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetailScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotEventTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotTimingDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 通常タイマー・遅延時の補完・テスターで共通の分析を1回実行する。
 * イベント側と同じ処理済み足・待機状態・計測値を使い、判定と描画の順序を揃える。
 * 制御クラスの生成・解放と状態の初期化は派生クラスのZigZagElliotChartLifecycleが担当する。
 */
class ElliotAnalysisExecutor {
protected:
    /** タイマー途絶中の補完でだけ描画を後続イベントへ送る。 */
    bool deferFallback;

    /** 判定済みで描画待ちの足。分析オブジェクトへの参照は保持しない。 */
    datetime pendingDrawBar;

    /** 補完描画を予約した時刻（ミリ秒）。 */
    ulong pendingDrawTick;

    /** テスター専用の進捗出力と保存成功件数。 */
    ZigZagElliotTesterProgress testerProgress;

    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** インジケータ設定。 */
    ZigZagElliotConfig config;

    /** ロガー。 */
    Logger logger;

    /** 通貨強弱制御。 */
    CurrencyStrengthPairRankController *currencyStrengthController;

    /** Elliott分析制御。 */
    ElliotAnalysisController *analysisController;

    /** 分析履歴の同期・必要本数・再要求状態。 */
    ElliotHistoryReadiness historyReadiness;

    /** チャート表示制御。 */
    ElliotChartController *chartController;

    /** MTF_3in3アラート制御。 */
    Mtf3In3AlertController *alertController;

    /** タイマー実行の場合true。 */
    bool timerMode;

    /** 分析の初回・間隔・前回試行時刻。 */
    ElliotAnalysisSchedule analysisSchedule;

    /** 現在の分析更新時に取得したJPY換算。再描画・行選択では更新しない。 */
    JpyPipConversion liveJpyConversion;

    /** 通常チャートの分析試行間隔・成功間隔・遅延を保持する診断値。 */
    UpdateTimingStats updateTimingStats;

    /** イベント全体と通常Timer間の空白を対応付ける診断。 */
    ZigZagElliotEventTiming eventTiming;

    /** 更新診断ログの文面と出力間隔を管理する。 */
    ZigZagElliotTimingDiagnostics timingDiagnostics;

    /** 分析の再試行をまたぐ足の処理状態・順位待ち・診断。 */
    ElliotAnalysisBarState analysisState;

    /** 処理済み足の配信停止中だけ有効な照合結果。 */
    ElliotIdleAnalysis idleAnalysis;

    /** 共有パネルに接続する保存アラートと保存M5観測の表示。 */
    ZigZagElliotSavedDisplays savedDisplays;

    /** 現在値と保存値を切り替える、単一のエリオットパネル。 */
    DrawElliotPanel *elliotPanel;

    /**
     * 時刻を取得できた足替わりでだけ、チャートと現在パネルの比較をまとめて解除する。
     */
    bool expireChartCorrection(const datetime fromBarTime) {
        if (fromBarTime <= 0 || !this.releaseChartCorrection(true, fromBarTime)) {
            return false;
        }

        ZigZagElliotLivePanelController::invalidateComparison(this.elliotPanel, this.alertController);

        return true;
    }

    /**
     * 再判定前と終了時は通常波動を描き直さず、チャートと元波動の参照だけを解除する。
     */
    bool releaseChartCorrection(const bool fromRestore, const datetime fromKeepBarTime = 0) {
        return ElliotAnalysisDrawController::releaseCorrection(this.analysisController, this.chartController,
            fromRestore, fromKeepBarTime);
    }

    /**
     * 通貨強弱更新、Elliott分析、描画および新規バー処理を実行する。
     *
     * テスターでは表示足の処理済みバーをスキップする。データ準備または
     * 分析に失敗した場合は処理済み時刻を更新せず、同一バーで再試行する。
     *
     * @param fromSource 分析の実行元
     * @param fromAnalysisDataReady 同じイベント内でデータ準備確認済みの場合true
     * @param fromMethod 呼出元のログ出力名
     * @return 分析後の波動描画まで進んだ場合true。アラートの成立とは独立。
     */
    bool executeAnalysis(const ElliotAnalysisSource fromSource, const bool fromAnalysisDataReady,
            const string fromMethod) {
        ElliotAnalysisUpdate update;
        update.source = fromSource;
        update.timerMode = this.timerMode;
        update.liveM1 = this.isLiveM1();
        update.liveM5 = this.timerMode && this.marketContext.timeFrame == PERIOD_M5;

        if (!this.beginAnalysisUpdate(update, fromMethod)) {
            return false;
        }

        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);

        this.updateCurrencyStrengthForAnalysis();

        ElliotAnalysisDebugTiming debugTiming;
        debugTiming.begin(this.logger, update.methodName);

        if (!this.prepareAnalysisUpdate(fromAnalysisDataReady, update, strengthBatch)) {
            return false;
        }

        {
            ElliotUpdateDetailScope timing(detailStrengthWait);
            update.executionInfo = this.currencyStrengthController.getExecutionInfo();

            this.analysisState.prepareStrength(update);
        }

        // 次の分析は同じ波動領域を書き換えるため、前回分は引き継がない。
        DrawChartActivity::cancelRegular();
        if (this.pendingDrawBar > 0) {
            DrawWorkload::recordCheck(fallbackSuperseded);
            this.pendingDrawBar = 0;
        }

        this.analyzeAndDrawUpdate(update);
        if (update.outcome != analysisWavesDrawn) {
            this.handleAnalysisFailure(update, strengthBatch);

            return false;
        }

        debugTiming.finish(this.logger, update.methodName);
        ElliotUpdateResult result = this.processAnalyzedBar(update);

        if (update.drawAfterDecision) {
            this.drawDecisionWaves(update, result);
        }

        this.finishAnalysisUpdate(update, result, strengthBatch);

        return true;
    }

    /**
     * 分析対象の価格系列が準備済みか判定する。
     *
     * 未同期の時間足だけ価格系列の取得を再要求し、次回実行へ持ち越す。
     *
     * @return 分析データが準備済みの場合true
     */
    bool isAnalysisDataReady() {
        return this.historyReadiness.isReady(this.logger);
    }

    /**
     * チャート未接続または遅延計測が無効なら開始時刻の取得を省く。
     */
    ulong startSlowOperation() {
        if (this.chartController == NULL) {
            return 0;
        }

        return this.chartController.startSlowOperation();
    }

    /**
     * チャートが利用できる場合だけ同じ区間の遅延計測を終了する。
     */
    void completeSlowOperation(const SlowOperationTimingStage fromStage, const ulong fromStarted) {
        if (this.chartController != NULL) {
            this.chartController.completeSlowOperation(fromStage, fromStarted);
        }
    }

    /**
     * 既存イベントの終了状態をINFOへ出力する。待機状態は表示だけで判定を変更しない。
     */
    void logTesterProgress(const string fromReason) {
        ElliotUpdateDiagnostics::logTesterProgress(fromReason, this.timerMode, this.historyReadiness,
            this.config, this.currencyStrengthController, this.testerProgress, this.analysisState.bars, this.logger);
    }

    /**
     * 前面の復帰描画を優先し、背面は端末とチャートごとに分散する。ティックの代替描画は1秒以上待つ。
     */
    void flushFallbackDraw(const bool fromTimer, const datetime fromBar) {
        if (this.pendingDrawBar <= 0) {
            return;
        }

        ulong now = GetTickCount64();
        ulong delay = 0;
        if (DrawChartActivity::isBackground()) {
            ulong group = ((ulong)(ChartID() % 17) + DrawSyncPolicy::getDisplayShift()) % 17;
            delay = 150 + group * 83;
        }

        if (!fromTimer && delay < 1000) {
            delay = 1000;
        }

        if ((fromBar <= 0 || fromBar == this.pendingDrawBar)
                && now >= this.pendingDrawTick && now - this.pendingDrawTick < delay) {
            return;
        }

        datetime bar = this.pendingDrawBar;
        this.pendingDrawBar = 0;
        if (this.chartController == NULL || this.analysisController == NULL
                || (fromBar > 0 && fromBar != bar)
                || iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0) != bar
                || this.analysisController.getElliotAll() == NULL) {
            DrawWorkload::recordCheck(fallbackExpired);

            return;
        }

        if (fromTimer) {
            DrawWorkload::recordCheck(fallbackRecoveryTimer);
        } else {
            DrawWorkload::recordCheck(fallbackRecoveryTick);
        }

        ulong started = GetMicrosecondCount();
        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);
        // 補完分析のスコープは終了済み。波動を先に描き、存在確認・補助線は復旧処理に引き継ぐ。
        this.chartController.setRecoveryDrawing(true);
        this.chartController.drawAll(this.analysisController.getElliotAll(), false);
        this.chartController.setRecoveryDrawing(false);
        this.recordWaveDuration(analysisCalculateFallback, started);
        this.completeAnalysisDraw(bar, strengthBatch);
        ulong completed = GetTickCount64();
        if (completed >= this.pendingDrawTick) {
            DrawWorkload::recordStatus(fallbackLatencyUs, fallbackLatencyMaxUs, (completed - this.pendingDrawTick) * 1000);
        }

        DrawWorkload::recordStatus(fallbackFlushUs, fallbackFlushMaxUs, GetMicrosecondCount() - started);
    }

private:
    /**
     * 分析に続く波動描画をタイマーと補完に分けて記録する。
     */
    void recordWaveDuration(const ElliotAnalysisSource fromSource, const ulong fromStarted) {
        if (fromSource == analysisCalculateFallback) {
            DrawWorkload::recordStatus(fallbackDrawUs, fallbackDrawMaxUs, GetMicrosecondCount() - fromStarted);
        } else if (fromSource == analysisTimer) {
            DrawWorkload::recordStatus(regularDrawUs, regularDrawMaxUs, GetMicrosecondCount() - fromStarted);
        }
    }

    /**
     * 計測開始時刻と分析対象足を記録し、実行する回だけ開始ログを出力する。
     * 足時刻未取得は準備中として計測し、テスターの処理済み足は進捗だけを更新する。
     */
    bool beginAnalysisUpdate(ElliotAnalysisUpdate &fromUpdate, const string fromMethod) {
        ElliotUpdateDetailScope timing(detailAnalysisPrepare);
        fromUpdate.started = GetMicrosecondCount();
        fromUpdate.startBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (fromUpdate.startBarTime == 0) {
            this.idleAnalysis.finishUpdate(updatePreparing);
            this.recordUpdateProcessingTime(fromUpdate, updatePreparing);

            return false;
        }

        if (!fromUpdate.timerMode && this.analysisState.bars.isProcessed(fromUpdate.startBarTime)) {
            this.logTesterProgress("");

            return false;
        }

        fromUpdate.methodName = fromMethod;
        LogUtil::printMethodStart(this.logger, fromUpdate.methodName);

        return true;
    }

    /**
     * 分析前の通貨強弱取得と既存の区間計測を実行する。
     */
    void updateCurrencyStrengthForAnalysis() {
        ElliotUpdateDetailScope timing(detailStrengthWait);
        if (this.currencyStrengthController != NULL) {
            ulong strengthStartMicroseconds = this.startSlowOperation();
            this.currencyStrengthController.update();
            this.completeSlowOperation(stageStrengthUpdate, strengthStartMicroseconds);
        }
    }

    /**
     * 依存オブジェクトと履歴準備を確認し、未準備なら今回の更新を終了する。
     * @param fromAnalysisDataReady 同じイベント内の準備確認を再利用する場合true。
     * @param fromUpdate 今回の計測開始時刻と分析対象の足。
     * @param fromStrengthBatch 分析未完了時に解除する再描画の保留。
     */
    bool prepareAnalysisUpdate(const bool fromAnalysisDataReady, ElliotAnalysisUpdate &fromUpdate,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        ElliotUpdateDetailScope timing(detailAnalysisPrepare);
        if (this.analysisController == NULL || this.currencyStrengthController == NULL) {
            fromUpdate.outcome = analysisDependenciesMissing;
        } else if (!fromAnalysisDataReady && !this.isAnalysisDataReady()) {
            fromUpdate.outcome = analysisHistoryWaiting;
        } else {
            return true;
        }

        this.handleAnalysisFailure(fromUpdate, fromStrengthBatch);

        return false;
    }

    /**
     * 波動分析と足時刻の確認を行い、補正対象の未処理足は描画を判定後に回す。
     */
    void analyzeAndDrawUpdate(ElliotAnalysisUpdate &fromUpdate) {
        if (fromUpdate.liveM1) {
            this.analysisSchedule.observeM1Bar(fromUpdate.startBarTime);
            this.analysisState.diagnostics.beginM1Analysis(fromUpdate.startBarTime);
        }

        this.eventTiming.markTimer(timerUpdate);
        bool reused = this.idleAnalysis.tryReuse(fromUpdate, this.analysisState.bars.isProcessed(fromUpdate.startBarTime),
            this.analysisController.getElliotAll(), this.logger);
        bool analysisSucceeded = reused || this.runWaveAnalysis(fromUpdate.executionInfo);
        this.eventTiming.markTimer(timerAnalysis);
        if (!analysisSucceeded) {
            fromUpdate.outcome = analysisWaveFailed;

            return;
        }

        ElliotAll *elliotAll = this.analysisController.getElliotAll();
        datetime analysisEndBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (reused) {
            this.liveJpyConversion.clear();
        }

        if (analysisEndBarTime == 0) {
            fromUpdate.outcome = analysisEndBarMissing;

            return;
        }

        // 分析中・再利用確認中に足が切り替わったら、新足の描画・判定は次の分析に任せる。
        if (analysisEndBarTime != fromUpdate.startBarTime) {
            fromUpdate.outcome = analysisBarChanged;
            if (fromUpdate.liveM1 && !reused) {
                this.analysisSchedule.requestM1Retry();
            }

            return;
        }

        this.eventTiming.markTimer(timerUpdate);
        bool processed = this.analysisState.bars.isProcessed(analysisEndBarTime);
        fromUpdate.drawAfterDecision = !processed && this.chartController != NULL
            && (this.config.useIndicatorDirectionCorrection || this.deferFallback);

        // 同一足の再分析では換算を維持し、背面の波動描画だけを次の期限に集約する。
        bool deferDraw = fromUpdate.drawAfterDecision
            || (processed && this.queueTimerWaves(fromUpdate, analysisEndBarTime, regularWaveSameBar));
        ulong drawStarted = GetMicrosecondCount();
        this.drawAnalyzedWaves(elliotAll, reused, deferDraw);
        if (!deferDraw) {
            this.recordWaveDuration(fromUpdate.source, drawStarted);
            this.eventTiming.markTimer(timerWaveDraw);
        }

        // 判定前の描画・換算中に足が切り替わった場合、旧足のCSV・通知・保存を行わない。
        if (!this.analysisState.bars.isProcessed(analysisEndBarTime)
                && iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0) != analysisEndBarTime) {
            fromUpdate.outcome = analysisBarChanged;
            if (fromUpdate.liveM1) {
                this.analysisSchedule.requestM1Retry();
            }

            return;
        }

        fromUpdate.endBarTime = analysisEndBarTime;
        fromUpdate.outcome = analysisWavesDrawn;
    }

    /**
     * 前回の換算値を破棄し、今回の通貨強弱を渡して波動分析を計測する。
     * @return 波動分析が完了した場合true。
     */
    bool runWaveAnalysis(CurrencyStrengthExecutionInfo &fromExecutionInfo) {
        ulong analysisStartMicroseconds = this.startSlowOperation();
        this.liveJpyConversion.clear();
        bool analysisSucceeded = this.analysisController.analyze(fromExecutionInfo, this.analysisSchedule.getIntervalSeconds());
        this.completeSlowOperation(stageElliotAnalysis, analysisStartMicroseconds);

        return analysisSucceeded;
    }

    /**
     * 通常チャートのM1タイマーだけで描画を予約する。画面状態は描画側で判定する。
     */
    bool queueTimerWaves(const ElliotAnalysisUpdate &fromUpdate, const datetime fromBar, const RegularWaveRequest fromRequest) {
        return fromUpdate.liveM1 && fromUpdate.source == analysisTimer && this.chartController != NULL
            && DrawChartActivity::queueRegular(fromBar, fromRequest);
    }

    /**
     * 未処理足の判定完了後に一度だけ描画する。順位待ち・未採用時は通常波動を使う。
     */
    void drawDecisionWaves(const ElliotAnalysisUpdate &fromUpdate, const ElliotUpdateResult fromResult) {
        this.eventTiming.markTimer(timerUpdate);
        if (fromResult == updateNewBar && this.config.useIndicatorDirectionCorrection) {
            ElliotAnalysisDrawController::applyDecisionCorrection(this.marketContext, fromUpdate.endBarTime,
                this.analysisController, this.alertController, this.chartController);
        } else if (fromResult == updateRetry) {
            ZigZagElliotLivePanelController::invalidateComparison(this.elliotPanel, this.alertController);
        }

        // 通常の新規足は保存・パネル更新をそのまま進め、波動描画だけを移す。
        if (fromResult == updateNewBar && this.queueTimerWaves(fromUpdate, fromUpdate.endBarTime, regularWaveNewBar)) {
            return;
        }

        if (this.deferFallback && fromUpdate.source == analysisCalculateFallback && fromResult == updateNewBar) {
            this.pendingDrawBar = fromUpdate.endBarTime;
            this.pendingDrawTick = GetTickCount64();
            DrawWorkload::recordCheck(fallbackQueued);

            return;
        }

        ulong drawStarted = GetMicrosecondCount();
        this.chartController.drawAll(this.analysisController.getElliotAll(), false);
        this.recordWaveDuration(fromUpdate.source, drawStarted);
        this.eventTiming.markTimer(timerWaveDraw);
    }

    /**
     * 換算値を判定前に固定し、補正判定や背面の描画期限を待つ場合は波動描画だけを保留する。
     */
    void drawAnalyzedWaves(ElliotAll *fromElliotAll, const bool fromReused, const bool fromDeferDraw) {
        ElliotAnalysisDrawController::drawAnalyzedWaves(fromElliotAll, this.marketContext.symbolName,
            this.liveJpyConversion, this.chartController, fromReused, fromDeferDraw);
    }

    /**
     * 準備待ちは補正比較を維持する。分析開始後の失敗だけ比較を破棄し、同じ足を再試行する。
     */
    void handleAnalysisFailure(const ElliotAnalysisUpdate &fromUpdate, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        if (fromUpdate.outcome == analysisDependenciesMissing || fromUpdate.outcome == analysisHistoryWaiting) {
            this.expireChartCorrection(fromUpdate.startBarTime);
            this.finishAnalysisUpdate(fromUpdate, updatePreparing, fromStrengthBatch);

            return;
        }

        this.releaseChartCorrection(true);
        ElliotAnalysisCompletion::handleAnalysisFailure(fromUpdate, fromUpdate.outcome == analysisWaveFailed,
            this.elliotPanel, this.alertController, this.logger);
        this.finishAnalysisUpdate(fromUpdate, updateRetry, fromStrengthBatch);
    }

    /**
     * 分析前後の足・順位対象時刻を確認し、新しい足だけCSV・アラートへ渡す。
     * @return 終了処理で再試行予約と処理済み時刻に反映する最終結果。
     */
    ElliotUpdateResult processAnalyzedBar(const ElliotAnalysisUpdate &fromUpdate) {
        ElliotUpdateDetailScope timing(detailAlertDecision);
        ElliotAll *elliotAll = this.analysisController.getElliotAll();

        bool retryCorrection = fromUpdate.liveM1 || fromUpdate.liveM5;
        bool requireRanks = retryCorrection && elliotAll != NULL && elliotAll.isCurrencyStrengthEntryFilterEnabled;
        ElliotUpdateResult result = this.analysisState.resolveBar(fromUpdate, requireRanks);
        if (fromUpdate.drawAfterDecision) {
            this.releaseChartCorrection(false);
        }

        if (result == updateNewBar) {
            result = this.processNewBar(elliotAll, fromUpdate.methodName, retryCorrection);
        }

        return result;
    }

    /**
     * 判定可能な新規足だけを対象に、テスターのCSV出力後にアラートを実行する。
     * 補正待ちと通知回数の復元待ちは同じ足で再試行する。
     */
    ElliotUpdateResult processNewBar(ElliotAll *fromElliotAll, const string fromMethod, const bool fromRetryCorrection) {
        return ElliotNewBarExecutor::processNewBar(fromElliotAll, fromMethod, fromRetryCorrection,
            this.timerMode, this.logger, this.analysisController, this.alertController, this.chartController,
            this.liveJpyConversion);
    }


    /**
     * 通常チャートのM1で専用の期限管理と計測を行う。
     */
    bool isLiveM1() {
        return this.timerMode && this.marketContext.timeFrame == PERIOD_M1;
    }

    /**
     * 分析済みの足に結果を反映し、描画・計測・テスター進捗を各試行につき一度だけ更新する。
     * 分析前・再試行時には描画を確定しない。分析失敗のログは失敗箇所で記録済み。
     * 描画済みの場合は成功ログを計測前、順位・補正待ちの終了ログを計測後に記録する。
     */
    void finishAnalysisUpdate(const ElliotAnalysisUpdate &fromUpdate, const ElliotUpdateResult fromResult,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        bool pending = ElliotAnalysisCompletion::finishBar(fromUpdate, fromResult,
            fromStrengthBatch, this.analysisSchedule,
            this.analysisState.bars, this.analysisState.diagnostics, this.logger);
        if (!pending && this.pendingDrawBar > 0 && this.deferFallback && fromResult == updateNewBar) {
            fromStrengthBatch.finish();
        } else if (!pending) {
            this.completeAnalysisDraw(fromUpdate.endBarTime, fromStrengthBatch);
        }

        bool succeeded = ElliotUpdateStatus::isSuccess(fromResult);
        if (succeeded) {
            LogUtil::printMethodEnd(this.logger, fromUpdate.methodName, true);
        }

        this.idleAnalysis.finishUpdate(fromResult);
        this.recordUpdateProcessingTime(fromUpdate, fromResult);
        if (!pending && !succeeded) {
            LogUtil::printMethodEnd(this.logger, fromUpdate.methodName, false);
        }
    }

    /**
     * 分析・アラート描画後にDBラベルの更新を依頼し、固定パネルを最後に一度だけ手前へ戻す。
     * 分析開始時から保留した再描画要求もここでまとめて反映する。
     */
    void completeAnalysisDraw(const datetime fromBarTime, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        {
            ElliotUpdateDetailScope timing(detailAlertDisplay);
            this.savedDisplays.updateAlerts(fromBarTime, this.chartController, this.timerMode);
        }

        ElliotUpdateDetailScope panelTiming(detailPanelRestore);
        ElliotAnalysisDrawController::restorePanels(this.savedDisplays, fromStrengthBatch,
            this.elliotPanel, this.alertController, this.analysisController, this.currencyStrengthController,
            this.config, this.marketContext.timeFrame, this.liveJpyConversion);
    }

    /**
     * 更新処理の所要時間と終了状態をチャートへ通知する。
     * 通知後の統計・ラベル更新時間は計測に含めない。
     *
     * @param fromUpdate 実行元と計測開始時刻を含む今回の分析情報
     * @param fromResult 分析更新の終了理由
     */
    void recordUpdateProcessingTime(const ElliotAnalysisUpdate &fromUpdate, const ElliotUpdateResult fromResult) {
        string reason = ElliotUpdateDiagnostics::recordUpdateProcessingTime(fromUpdate, fromResult,
            this.timingDiagnostics, this.updateTimingStats, this.chartController, this.analysisState.diagnostics);
        this.logTesterProgress(reason);
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH
