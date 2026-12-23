//+------------------------------------------------------------------+
//|                                       ElliotAnalysisExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH
#define MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ElliotNewBarExecutor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisCompletion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotHistoryReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotAnalysisDrawController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDrawScope.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairRankController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthWaitState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAnalysisDebugTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotBarDiagnostics.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetail.mqh>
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

    /** 通常更新とテスターで共有する処理済み足の状態。 */
    ElliotBarProcessingState barProcessingState;

    /** LIVEで観測した未処理足と処理済み時刻の進み方の診断。 */
    ElliotBarDiagnostics barDiagnostics;

    /** 通貨強弱取得側と同じ設定で判定待ちの期間を決める。 */
    CurrencyStrengthGapRequirements gapRequirements;

    /** 通貨強弱の固定対象M5と、準備完了・待機中・期限切れの管理。 */
    CurrencyStrengthWaitState currencyStrengthWaitState;

    /** 共有パネルに接続する保存アラートと保存M5観測の表示。 */
    ZigZagElliotSavedDisplays savedDisplays;

    /** 現在値と保存値を切り替える、単一のエリオットパネル。 */
    DrawElliotPanel *elliotPanel;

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
        ulong prepareTick = ElliotUpdateDetail::start();
        bool started = this.beginAnalysisUpdate(update, fromMethod);
        ElliotUpdateDetail::finish(detailAnalysisPrepare, prepareTick);
        if (!started) {
            return false;
        }

        ZigZagElliotStrengthBatch strengthBatch(this.currencyStrengthController, this.chartController);

        ulong strengthWaitTick = ElliotUpdateDetail::start();
        this.updateCurrencyStrengthForAnalysis();
        ElliotUpdateDetail::finish(detailStrengthWait, strengthWaitTick);

        ElliotAnalysisDebugTiming debugTiming;
        debugTiming.begin(this.logger, update.methodName);

        prepareTick = ElliotUpdateDetail::start();
        bool prepared = this.prepareAnalysisUpdate(fromAnalysisDataReady, update, strengthBatch);
        ElliotUpdateDetail::finish(detailAnalysisPrepare, prepareTick);
        if (!prepared) {
            return false;
        }

        strengthWaitTick = ElliotUpdateDetail::start();
        update.executionInfo = this.currencyStrengthController.getExecutionInfo();

        // 初回の対象M5を分析前に固定し、分析中に枠を跨いでも判定時刻をずらさない。
        this.currencyStrengthWaitState.prepare(this.gapRequirements.needsWait(),
            update.startBarTime, this.barProcessingState.getLastProcessedTime(), update.executionInfo);
        ElliotUpdateDetail::finish(detailStrengthWait, strengthWaitTick);

        update.endBarTime = this.analyzeAndDrawUpdate(update, strengthBatch);
        if (update.endBarTime == 0) {
            return false;
        }

        debugTiming.finish(this.logger, update.methodName);
        ulong alertDecisionTick = ElliotUpdateDetail::start();
        ElliotUpdateResult result = this.processAnalyzedBar(update);
        ElliotUpdateDetail::finish(detailAlertDecision, alertDecisionTick);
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
            this.config, this.currencyStrengthController, this.testerProgress, this.barProcessingState, this.logger);
    }

private:
    /**
     * 計測開始時刻と分析対象足を記録し、実行する回だけ開始ログを出力する。
     * 足時刻未取得は準備中として計測し、テスターの処理済み足は進捗だけを更新する。
     */
    bool beginAnalysisUpdate(ElliotAnalysisUpdate &fromUpdate, const string fromMethod) {
        fromUpdate.started = GetMicrosecondCount();
        fromUpdate.startBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (fromUpdate.startBarTime == 0) {
            this.recordUpdateProcessingTime(fromUpdate, updatePreparing);

            return false;
        }

        if (!fromUpdate.timerMode && this.barProcessingState.isProcessed(fromUpdate.startBarTime)) {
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
    bool prepareAnalysisUpdate(const bool fromAnalysisDataReady, const ElliotAnalysisUpdate &fromUpdate,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        if (this.analysisController == NULL || this.currencyStrengthController == NULL
                || (!fromAnalysisDataReady && !this.isAnalysisDataReady())) {
            this.finishAnalysisUpdate(fromUpdate, updatePreparing, fromStrengthBatch);

            return false;
        }

        return true;
    }

    /**
     * 波動分析・JPY換算・描画を順に実行し、分析後の現在足時刻を返す。
     * @return 分析または足時刻取得失敗時は終了処理を済ませて0。
     */
    datetime analyzeAndDrawUpdate(ElliotAnalysisUpdate &fromUpdate, ZigZagElliotStrengthBatch &fromStrengthBatch) {
        if (fromUpdate.liveM1) {
            this.analysisSchedule.observeM1Bar(fromUpdate.startBarTime);
            this.barDiagnostics.beginM1Analysis(fromUpdate.startBarTime);
        }

        this.eventTiming.markTimer(timerUpdate);
        bool analysisSucceeded = this.runWaveAnalysis(fromUpdate.executionInfo);
        this.eventTiming.markTimer(timerAnalysis);
        if (!analysisSucceeded) {
            this.handleAnalysisFailure(fromUpdate, true, fromStrengthBatch);

            return 0;
        }

        ElliotAll *elliotAll = this.analysisController.getElliotAll();
        datetime analysisEndBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (analysisEndBarTime == 0) {
            this.handleAnalysisFailure(fromUpdate, false, fromStrengthBatch);

            return 0;
        }

        this.eventTiming.markTimer(timerUpdate);
        this.drawAnalyzedWaves(elliotAll);
        this.eventTiming.markTimer(timerWaveDraw);

        return analysisEndBarTime;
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
     * 分析と足時刻の取得が成功したときだけ換算値を固定し、波動を描画する。
     */
    void drawAnalyzedWaves(ElliotAll *fromElliotAll) {
        ElliotAnalysisDrawController::drawAnalyzedWaves(fromElliotAll, this.marketContext.symbolName,
            this.liveJpyConversion, this.chartController);
    }

    /**
     * 分析結果または分析終了時の足時刻が得られない場合に、同じ足を再試行できる状態へ戻す。
     * @param fromAnalysisNotReady 波動分析自体が未完了で、再試行ログを出力する場合true。
     */
    void handleAnalysisFailure(const ElliotAnalysisUpdate &fromUpdate, const bool fromAnalysisNotReady,
            ZigZagElliotStrengthBatch &fromStrengthBatch) {
        ElliotAnalysisCompletion::handleAnalysisFailure(fromUpdate, fromAnalysisNotReady,
            this.elliotPanel, this.alertController, this.logger);
        this.finishAnalysisUpdate(fromUpdate, updateRetry, fromStrengthBatch);
    }

    /**
     * 分析前後の足・順位対象時刻を確認し、新しい足だけCSV・アラートへ渡す。
     * @return 終了処理で再試行予約と処理済み時刻に反映する最終結果。
     */
    ElliotUpdateResult processAnalyzedBar(const ElliotAnalysisUpdate &fromUpdate) {
        ElliotAll *elliotAll = this.analysisController.getElliotAll();

        bool liveM1 = fromUpdate.liveM1;
        bool requireRanks = liveM1 && elliotAll != NULL && elliotAll.isCurrencyStrengthEntryFilterEnabled;
        datetime decisionTime = 0;
        ElliotUpdateResult result = ElliotBarDecision::resolve(this.barProcessingState.isProcessed(fromUpdate.endBarTime),
            fromUpdate.startBarTime, fromUpdate.endBarTime, fromUpdate.executionInfo, this.gapRequirements, this.currencyStrengthWaitState,
            liveM1, requireRanks, decisionTime);
        if (liveM1 && decisionTime > 0) {
            this.barDiagnostics.recordM1Time(fromUpdate.endBarTime, decisionTime);
        }

        if (result == updateNewBar) {
            result = this.processNewBar(elliotAll, fromUpdate.methodName, liveM1);
        }

        return result;
    }

    /**
     * 判定可能な新規足だけを対象に、テスターのCSV出力後にアラートを実行する。
     * LIVEのM1で補正が未準備の場合だけ同じ足の再判定を許可する。
     */
    ElliotUpdateResult processNewBar(ElliotAll *fromElliotAll, const string fromMethod, const bool fromLiveM1) {
        return ElliotNewBarExecutor::processNewBar(fromElliotAll, fromMethod, fromLiveM1,
            this.timerMode, this.logger, this.analysisController, this.alertController, this.chartController,
            this.liveJpyConversion);
    }


    /**
     * 通常チャートのM1でのみ順位・補正待ちの再試行を行う。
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
            this.barProcessingState, this.barDiagnostics, this.logger);
        if (!pending) {
            this.completeAnalysisDraw(fromUpdate.endBarTime, fromStrengthBatch);
        }

        bool succeeded = ElliotUpdateStatus::isSuccess(fromResult);
        if (succeeded) {
            LogUtil::printMethodEnd(this.logger, fromUpdate.methodName, true);
        }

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
        ulong alertDisplayTick = ElliotUpdateDetail::start();
        this.savedDisplays.updateAlerts(fromBarTime, this.chartController, this.timerMode);
        ElliotUpdateDetail::finish(detailAlertDisplay, alertDisplayTick);

        ulong panelRestoreTick = ElliotUpdateDetail::start();
        ElliotAnalysisDrawController::restorePanels(this.savedDisplays, fromStrengthBatch,
            this.elliotPanel, this.alertController, this.analysisController, this.currencyStrengthController,
            this.config, this.marketContext.timeFrame, this.liveJpyConversion);
        ElliotUpdateDetail::finish(detailPanelRestore, panelRestoreTick);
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
            this.timingDiagnostics, this.updateTimingStats, this.chartController, this.barDiagnostics);
        this.logTesterProgress(reason);
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_ANALYSIS_EXECUTOR_MQH
