#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\H1RangeWarningAnalyzer.mqh>
#include <Mstng\Elliot\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M1Indicator.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorAnalysisReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorEvaluationObserver.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorResultBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * 1通貨ずつ通常版M1条件を評価し、分析資源への参照を残さず結果を返す。
 * 判定中の足交代・気配不足は破棄し、同じ足で確認できた判定だけ回数へ反映する。
 */
class ZigZagElliotMonitorEvaluator {
public:
    /**
     * 未初期化状態で作成する。
     */
    ZigZagElliotMonitorEvaluator() {
        this.initialized = false;
        this.evaluationStartedMicros = 0;
        this.sharedStrengthProvider = NULL;
    }

    /**
     * M1初期条件の監視設定を保持する。
     *
     * @return 対応する設定で初期化できた場合true。
     */
    bool initialize(ZigZagElliotMonitorConfig &fromConfig) {
        this.destroy();
        if (fromConfig.retrySeconds < 1 || !fromConfig.entryConfig.m1DirectionCorrectionEnabled
                || !fromConfig.entryConfig.currencyStrengthEnabled
                || !fromConfig.entryConfig.currencyStrengthEntryFilterEnabled
                || fromConfig.entryConfig.m1CurrencyStrengthGapDirectionMode
                    != M1_CURRENCY_STRENGTH_GAP_OFF) {
            return false;
        }

        this.config = fromConfig;
        this.sharedStrengthProvider = new CurrencyStrengthExecutionInfoProvider(
            fromConfig.entryConfig.currencyStrengthDatabaseFileName,
            fromConfig.entryConfig.currencyStrengthDatabaseSplitByYear,
            fromConfig.entryConfig.currencyStrengthDatabaseUseCommonFolder,
            fromConfig.entryConfig.currencyStrengthDatabaseProfile,
            CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT,
            fromConfig.entryConfig.currencyStrengthRefreshSeconds,
            fromConfig.entryConfig.currencyStrengthVoteWeightMode,
            true
        );
        if (this.sharedStrengthProvider == NULL) {
            return false;
        }

        this.initialized = true;

        return true;
    }

    /**
     * M1新バーまたは同じ足のデータ待機を評価する。
     *
     * @param fromState 呼び出し元が所有する通貨ごとの継続状態。
     * @param fromResult 分析オブジェクトに依存しない今回の結果。
     * @param fromObserver 実際の確認開始を通知する表示担当。省略時は通知しない。
     * @return 今回確認を試みた場合true。完了済み・再試行間隔内はfalse。
     */
    bool evaluate(ZigZagElliotMonitorSymbolState &fromState,
            ZigZagElliotMonitorResult &fromResult,
            ZigZagElliotMonitorEvaluationObserver *fromObserver = NULL) {
        if (!this.initialized) {
            return false;
        }

        ulong nowTick = GetTickCount64();
        datetime currentBarTime = 0;
        if (fromState.symbolName != "") {
            currentBarTime = iTime(fromState.symbolName, PERIOD_M1, 0);
        }

        if (!fromState.evaluationState.tryBegin(currentBarTime, nowTick, this.config.retrySeconds)) {
            return false;
        }

        if (fromObserver != NULL) {
            fromObserver.onEvaluationStarted(fromState);
        }

        // 開始表示の描画と後続のチャート起動を、確認処理の計測へ含めない。
        this.evaluationStartedMicros = GetMicrosecondCount();
        fromResult.reset();
        fromResult.barTime = currentBarTime;
        fromResult.targetM5BarTime = fromState.evaluationState.getTargetM5BarTime();
        if (fromState.symbolName == "") {
            fromResult.status = ZIGZAG_MONITOR_ERROR;
            fromResult.message = "銘柄を解決できません";
            fromResult.shortMessage = "銘柄不明";

            return this.finish(fromState, fromResult);
        }

        if (currentBarTime <= 0) {
            fromResult.message = "M1価格履歴の取得待ち";
            fromResult.shortMessage = "履歴待ち";

            return this.finish(fromState, fromResult);
        }

        MqlTick quote;
        if (!this.getFreshQuote(fromState, quote)) {
            fromResult.message = "最新気配・現在足の更新待ち";
            fromResult.shortMessage = "気配待ち";

            return this.finish(fromState, fromResult);
        }

        if (!this.prepareStrengthProvider(fromState)) {
            fromResult.status = ZIGZAG_MONITOR_ERROR;
            fromResult.message = "通貨属性・順位取得設定を確認してください";
            fromResult.shortMessage = "設定エラー";

            return this.finish(fromState, fromResult);
        }

        CurrencyStrengthExecutionInfo executionInfo;
        bool strengthReady = fromState.strengthProvider.load(fromState.evaluationState.getTargetM5BarTime(), executionInfo);
        // 増減履歴は参考表示だけに使い、現在順位の取得状態で判定を進める。
        fromResult.strength.capture(executionInfo, fromState.evaluationState.getTargetM5BarTime());
        if (!strengthReady) {
            fromResult.message = "同じM5時刻の通貨順位の取得待ち";
            fromResult.shortMessage = "順位待ち";
            if (executionInfo.status == CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR) {
                fromResult.status = ZIGZAG_MONITOR_ERROR;
                fromResult.message = "通貨順位の読み取りエラー（再確認待ち）";
                fromResult.shortMessage = "順位エラー";
            }

            return this.finish(fromState, fromResult);
        }

        // データ取得中に別のM1へ移った場合は、古い順位で確定させない。
        if (!this.getFreshQuote(fromState, quote)) {
            fromResult.message = "取得中に足が更新されました";
            fromResult.shortMessage = "足更新待ち";

            return this.finish(fromState, fromResult);
        }

        if (!fromResult.details.checkStrength(executionInfo)) {
            fromResult.status = ZIGZAG_MONITOR_NOT_MATCHED;
            fromResult.completed = true;
            fromResult.message = "通貨強弱・中短期の方向条件が未達";
            fromResult.shortMessage = "強弱未達";

            return this.finish(fromState, fromResult);
        }

        if (!this.analysisReadiness.prepareHistory(fromState.symbolName)) {
            fromResult.message = "MN1～M1の分析履歴の準備待ち";
            fromResult.shortMessage = "履歴待ち";

            return this.finish(fromState, fromResult);
        }

        if (!this.prepareAnalysisResources(fromState)) {
            fromResult.status = ZIGZAG_MONITOR_ERROR;
            fromResult.message = "分析資源の作成に失敗しました";
            fromResult.shortMessage = "分析エラー";

            return this.finish(fromState, fromResult);
        }

        string oscillatorWaitingMessage = "";
        if (!this.analysisReadiness.prepareOscillatorData(fromState.symbolName,
                fromState.oscillatorHandlePool, oscillatorWaitingMessage)) {
            fromResult.message = oscillatorWaitingMessage;
            fromResult.shortMessage = "指標待ち";

            return this.finish(fromState, fromResult);
        }

        if (!this.getFreshQuote(fromState, quote)) {
            fromResult.message = "分析開始時の気配・足更新待ち";
            fromResult.shortMessage = "気配待ち";

            return this.finish(fromState, fromResult);
        }

        fromResult.analysisAttempted = true;
        this.evaluateAnalysis(fromState, executionInfo, quote, fromResult);

        return this.finish(fromState, fromResult);
    }

    /**
     * 評価の受付を停止して共有順位取得先を解放する。借用するStateの解放後に呼び出す。
     */
    void destroy() {
        this.initialized = false;
        this.evaluationStartedMicros = 0;
        if (this.sharedStrengthProvider != NULL) {
            delete this.sharedStrengthProvider;
            this.sharedStrengthProvider = NULL;
        }
    }

    /**
     * 全通貨確認後に同じM1の最新気配と3pips以内のスプレッドを確認する。
     * 再分析・シグナル回数加算は行わず、選定用スプレッドだけ更新する。
     */
    bool prepareAutoDisplay(ZigZagElliotMonitorSymbolState &fromState, const datetime fromBarTime) {
        MqlTick quote;
        if (!this.initialized || fromBarTime <= 0 || !fromState.result.completed
                || fromState.result.barTime != fromBarTime || fromState.result.status != ZIGZAG_MONITOR_ENTRY
                || fromState.evaluationState.getEvaluationBarTime() != fromBarTime
                || !this.getFreshQuote(fromState, quote)) {
            return false;
        }

        double pipSize = RateUtil::getPoint(fromState.marketContext)
            * RateUtil::getPipInPoints(fromState.marketContext);
        if (!MathIsValidNumber(pipSize) || pipSize <= 0.0) {
            return false;
        }

        // 3pips超を丸めて通さないよう、表示用のpips丸めは行わない。
        double spread = (quote.ask - quote.bid) / pipSize;
        if (!MathIsValidNumber(spread) || spread < 0.0 || spread > 3.0 + 0.000000001) {
            return false;
        }

        fromState.result.priority.spreadPips = spread;

        return true;
    }

private:
    /** 価格履歴と指標バッファの分析準備確認。 */
    ZigZagElliotMonitorAnalysisReadiness analysisReadiness;

    /** 初期化が完了している場合true。 */
    bool initialized;

    /** 開始表示の更新後に記録した、現在の確認処理の開始時刻。 */
    ulong evaluationStartedMicros;

    /** 通常版M1条件と監視の再確認間隔。 */
    ZigZagElliotMonitorConfig config;

    /** Monitor内の通貨間で現在順位を共有する所有インスタンス。 */
    CurrencyStrengthExecutionInfoProvider *sharedStrengthProvider;

    /**
     * 今回の結果を値で確定し、完了したM1だけ処理済みにする。
     */
    bool finish(ZigZagElliotMonitorSymbolState &fromState,
            ZigZagElliotMonitorResult &fromResult) {
        fromResult.evaluatedAtSrv = TimeCurrent();
        fromResult.durationMs = (double)(GetMicrosecondCount() - this.evaluationStartedMicros) / 1000.0;
        fromState.evaluationState.complete(fromResult.completed, fromResult.barTime);

        return true;
    }

    /**
     * 対象M1・M5が現在枠のままで、30秒以内の有効な気配があるか確認する。
     */
    bool getFreshQuote(ZigZagElliotMonitorSymbolState &fromState, MqlTick &fromQuote) {
        datetime serverTime = TimeTradeServer();
        if (serverTime <= 0) {
            serverTime = TimeCurrent();
        }

        if (fromState.evaluationState.getEvaluationBarTime() <= 0 || serverTime < fromState.evaluationState.getEvaluationBarTime()
                || serverTime >= fromState.evaluationState.getEvaluationBarTime() + 60
                || (datetime)((long)serverTime - (long)serverTime % 300) != fromState.evaluationState.getTargetM5BarTime()
                || iTime(fromState.symbolName, PERIOD_M1, 0) != fromState.evaluationState.getEvaluationBarTime()
                || iTime(fromState.symbolName, PERIOD_M5, 0) != fromState.evaluationState.getTargetM5BarTime()
                || !SymbolInfoTick(fromState.symbolName, fromQuote)) {
            return false;
        }

        return MathIsValidNumber(fromQuote.bid) && MathIsValidNumber(fromQuote.ask)
            && fromQuote.bid > 0.0 && fromQuote.ask >= fromQuote.bid
            && fromQuote.time >= fromState.evaluationState.getEvaluationBarTime()
            && fromQuote.time < fromState.evaluationState.getEvaluationBarTime() + 60
            && fromQuote.time <= serverTime + 2 && serverTime - fromQuote.time <= 30;
    }

    /**
     * 対象に選ばれた通貨の取得先だけを遅延生成する。
     */
    bool prepareStrengthProvider(ZigZagElliotMonitorSymbolState &fromState) {
        if (fromState.strengthProvider != NULL) {
            return true;
        }

        fromState.strengthProvider = new ZigZagElliotMonitorStrengthProvider();
        if (fromState.strengthProvider == NULL) {
            return false;
        }

        if (!fromState.strengthProvider.initialize(fromState.marketContext, this.config.entryConfig,
                this.sharedStrengthProvider)) {
            delete fromState.strengthProvider;
            fromState.strengthProvider = NULL;

            return false;
        }

        return true;
    }

    /**
     * 条件候補に限って通貨別の回数管理とハンドルを生成する。
     */
    bool prepareAnalysisResources(ZigZagElliotMonitorSymbolState &fromState) {
        if (fromState.signalCount == NULL) {
            fromState.signalCount = new SignalCount(fromState.marketContext);
        }

        if (fromState.oscillatorHandlePool == NULL) {
            fromState.oscillatorHandlePool = new OscillatorHandlePool(fromState.marketContext);
            if (fromState.oscillatorHandlePool != NULL) {
                fromState.oscillatorHandlePool.setTimeframesFromMn1To();
            }
        }

        return fromState.signalCount != NULL && fromState.oscillatorHandlePool != NULL;
    }

    /**
     * 通常版と同じM1のみのGMMA条件で、描画・メール経路なしの判定クラスを生成する。
     */
    ExpertAdvisorMTF_3in3 *createStrategy(MarketContext &fromMarketContext) {
        return new ExpertAdvisorMtf3In3M1Indicator(fromMarketContext, false,
            this.config.entryConfig.m1DirectionCorrectionEnabled, false);
    }

    /**
     * 通貨ごとの元分析・判定オブジェクトを再利用し、同じ足の結果だけ採用する。
     * 結果の値コピー後は補正分析・波動結果と借用参照を破棄する。
     */
    void evaluateAnalysis(ZigZagElliotMonitorSymbolState &fromState,
            CurrencyStrengthExecutionInfo &fromExecutionInfo, const MqlTick &fromQuote,
            ZigZagElliotMonitorResult &fromResult) {
        if (fromState.analysis == NULL) {
            fromState.analysis = new ElliotAll(fromState.marketContext);
        }

        if (fromState.strategy == NULL) {
            fromState.strategy = this.createStrategy(fromState.marketContext);
        }

        ElliotAll *original = fromState.analysis;
        ExpertAdvisorMTF_3in3 *strategy = fromState.strategy;
        if (original == NULL || strategy == NULL) {
            fromState.clearAnalysisResults();
            fromResult.status = ZIGZAG_MONITOR_ERROR;
            fromResult.message = "M1判定の作成に失敗しました";
            fromResult.shortMessage = "分析エラー";

            return;
        }

        original.isTimer = true;
        original.timerSeconds = this.config.retrySeconds;
        original.isSendMail = false;
        original.isMailValidationFileEnabled = false;
        original.isH1DisplayWaveEntryLimitEnabled = false;
        original.isCurrencyStrengthEntryFilterEnabled = true;
        original.setAnalysisStartTimeFrame(ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame());
        original.setOscillatorHandlePool(fromState.oscillatorHandlePool);
        original.setCurrencyStrengthExecutionInfo(fromExecutionInfo);

        if (!original.analyze(fromQuote) || original.elliotCurrent == NULL
                || original.elliotCurrent.getLatestPoint2() == NULL) {
            fromResult.message = "波動・オシレーターの分析準備待ち";
            fromResult.shortMessage = "分析待ち";
        } else if (!this.isEvaluationStable(fromState, original)) {
            fromResult.message = "分析対象の足・気配の再確認待ち";
            fromResult.shortMessage = "再確認待ち";
        } else {
            datetime signalTime = original.elliotCurrent.getLatestPoint2().barTime;
            bool signalIsBuy = original.elliotCurrent.isBuy;
            SignalCount provisionalCount(fromState.marketContext);
            strategy.analyze(original, GetPointer(provisionalCount));
            Mtf3In3AlertResult alertResult = strategy.getAlertResult();

            // 補正再分析も終了してから確認し、破棄する評価は本物の回数を消費しない。
            if (!this.isEvaluationStable(fromState, original)) {
                fromResult.message = "判定中の足交代・気配不足（再確認待ち）";
                fromResult.shortMessage = "再確認待ち";
            } else if (strategy.isJudgmentPreparationPending()) {
                fromResult.status = ZIGZAG_MONITOR_WAITING;
                fromResult.completed = false;
                fromResult.message = "補正分析の準備待ち（再確認します）";
                fromResult.shortMessage = "補正待ち";
            } else {
                ZigZagElliotMonitorResultBuilder::captureJudgment(original, strategy, fromExecutionInfo,
                    signalTime, signalIsBuy, fromResult);
                if (alertResult.isJudge) {
                    int signalCount = fromState.signalCount.addCount(signalTime, signalIsBuy);
                    ZigZagElliotMonitorResultBuilder::applySignalCount(strategy, alertResult, signalCount, fromResult);
                    if (fromResult.status == ZIGZAG_MONITOR_ENTRY) {
                        JpyPipConversion conversion;
                        conversion.clear();
                        H1RangeWarning range;
                        H1RangeWarningAnalyzer::build(strategy.getJudgmentElliotAll(), true, 0.0,
                            signalIsBuy, conversion, range, H1_RANGE_WARNING_P75);
                        fromResult.priority.capture(range);
                    }
                }
            }

            // ローカルの仮回数管理がスコープを抜ける前に借用参照を解除する。
            fromState.clearAnalysisResults();

            return;
        }

        fromState.clearAnalysisResults();
    }

    /**
     * 対象M1・M5枠、最新気配の鮮度と元分析の参照・時刻を確認する。
     * 同じ足の通常のティック変動は許容し、採用した開始時気配で判定する。
     * 補正再分析の内部にある元OHLC照合は、既存クラスの規則を維持する。
     */
    bool isEvaluationStable(ZigZagElliotMonitorSymbolState &fromState,
            ElliotAll *fromOriginal) {
        MqlTick currentQuote;
        if (fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded
                || fromOriginal.marketContext.symbolName != fromState.symbolName
                || fromOriginal.marketContext.timeFrame != PERIOD_M1
                || fromOriginal.elliotCurrent == NULL
                || fromOriginal.elliotCurrent != fromOriginal.getElliot(PERIOD_M1)
                || !this.getFreshQuote(fromState, currentQuote)) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1
        };
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromOriginal.getElliot(timeFrames[i]);
            if (elliot == NULL || elliot.getLatestPoint() == NULL || elliot.getLatestWave() == NULL
                    || elliot.marketContext.symbolName != fromState.symbolName
                    || elliot.marketContext.timeFrame != timeFrames[i]
                    || elliot.currentOhlcBarTime <= 0 || elliot.previousOhlcBarTime <= 0
                    || elliot.previousOhlcBarTime >= elliot.currentOhlcBarTime) {
                return false;
            }

            if ((timeFrames[i] == PERIOD_M1 && elliot.currentOhlcBarTime != fromState.evaluationState.getEvaluationBarTime())
                    || (timeFrames[i] == PERIOD_M5 && elliot.currentOhlcBarTime != fromState.evaluationState.getTargetM5BarTime())) {
                return false;
            }
        }

        return this.getFreshQuote(fromState, currentQuote);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH
