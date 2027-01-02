//+------------------------------------------------------------------+
//|                                 ZigZagElliotMonitorEvaluator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH

#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthProviderFactory.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorAnalysisReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorAnalysisRunner.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluationGuard.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluationObserver.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 1通貨ずつ通常版と共通の判定条件を評価し、分析資源への参照を残さず結果を返す。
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
     * 監視足に応じた初期設定を保持する。
     *
     * @return 対応する設定で初期化できた場合true。
     */
    bool initialize(ZigZagElliotMonitorConfig &fromConfig) {
        this.destroy();
        if (fromConfig.retrySeconds < 1 || !fromConfig.entryConfig.useIndicatorDirectionCorrection
                || (_Period == PERIOD_M1 && !fromConfig.entryConfig.m1DirectionCorrectionEnabled)
                || (_Period == PERIOD_M5 && !fromConfig.entryConfig.m5D1ToM5EntryPolicyEnabled)
                || !fromConfig.entryConfig.currencyStrengthEnabled
                || !fromConfig.entryConfig.currencyStrengthEntryFilterEnabled
                || fromConfig.entryConfig.m1CurrencyStrengthGapDirectionMode
                    != M1_CURRENCY_STRENGTH_GAP_OFF) {
            return false;
        }

        this.config = fromConfig;
        CurrencyStrengthReadSettings settings;
        settings.initialize(fromConfig.entryConfig);
        this.sharedStrengthProvider = CurrencyStrengthProviderFactory::createExecution(
            settings, CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT, true);
        if (this.sharedStrengthProvider == NULL) {
            return false;
        }

        this.initialized = true;

        return true;
    }

    /**
     * 監視足の新バーまたは同じ足のデータ待機を評価する。
     *
     * @param fromState 呼び出し元が所有する通貨ごとの継続状態。
     * @param fromResult 分析オブジェクトに依存しない今回の結果。
     * @param fromObserver 実際の確認開始を通知する表示担当。省略時は通知しない。
     * @return 今回確認を試みた場合true。完了済み・再試行間隔内はfalse。
     */
    bool evaluate(ZigZagElliotMonitorSymbolState &fromState,
            ZigZagElliotMonitorResult &fromResult,
            ZigZagElliotMonitorEvaluationObserver *fromObserver = NULL) {
        if (!this.beginEvaluation(fromState, fromResult, fromObserver)) {
            return false;
        }

        MqlTick quote;
        CurrencyStrengthExecutionInfo executionInfo;
        if (this.prepareQuote(fromState, fromResult, quote)
                && this.evaluateStrength(fromState, fromResult, quote, executionInfo)
                && this.prepareAnalysis(fromState, fromResult, quote)) {
            fromResult.analysisAttempted = true;
            ZigZagElliotMonitorAnalysisRunner::evaluateAnalysis(fromState, executionInfo, quote, this.config, fromResult);
        }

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
     * 全通貨確認後に気配の有効期限と監視足別のスプレッド上限を再確認する。
     * 再分析・シグナル回数加算は行わず、選定用スプレッドだけ更新する。
     */
    bool prepareAutoDisplay(ZigZagElliotMonitorSymbolState &fromState, const datetime fromBarTime) {
        return this.initialized && ZigZagElliotMonitorEvaluationGuard::prepareAutoDisplay(fromState, fromBarTime);
    }

private:
    /** 価格履歴と指標バッファの分析準備確認。 */
    ZigZagElliotMonitorAnalysisReadiness analysisReadiness;

    /** 初期化が完了している場合true。 */
    bool initialized;

    /** 開始表示の更新後に記録した、現在の確認処理の開始時刻。 */
    ulong evaluationStartedMicros;

    /** 通常版と共通の判定条件と監視の再確認間隔。 */
    ZigZagElliotMonitorConfig config;

    /** Monitor内の通貨間で現在順位を共有する所有インスタンス。 */
    CurrencyStrengthExecutionInfoProvider *sharedStrengthProvider;

    /**
     * 評価を受け付けた場合だけ表示更新後に計測と結果初期化を開始する。
     */
    bool beginEvaluation(ZigZagElliotMonitorSymbolState &fromState, ZigZagElliotMonitorResult &fromResult,
            ZigZagElliotMonitorEvaluationObserver *fromObserver) {
        if (!this.initialized) {
            return false;
        }

        ulong nowTick = GetTickCount64();
        datetime currentBarTime = 0;
        if (fromState.symbolName != "") {
            currentBarTime = iTime(fromState.symbolName, _Period, 0);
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

        return true;
    }

    /**
     * 銘柄・現在足・最新気配の順で評価の前提を確認する。
     */
    bool prepareQuote(ZigZagElliotMonitorSymbolState &fromState, ZigZagElliotMonitorResult &fromResult,
            MqlTick &fromQuote) {
        if (fromState.symbolName == "") {
            fromResult.setPending("銘柄を解決できません", "銘柄不明", ZIGZAG_MONITOR_ERROR);

            return false;
        }

        if (fromResult.barTime <= 0) {
            fromResult.setPending(MonitorFrame::label() + "価格履歴の取得待ち", "履歴待ち");

            return false;
        }

        if (!ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, fromQuote)) {
            fromResult.setPending("最新気配・現在足の更新待ち", "気配待ち");

            return false;
        }

        return true;
    }

    /**
     * 受付時に固定したM5の順位を取得し、足交代を確認してから強弱を判定する。
     */
    bool evaluateStrength(ZigZagElliotMonitorSymbolState &fromState, ZigZagElliotMonitorResult &fromResult,
            MqlTick &fromQuote, CurrencyStrengthExecutionInfo &fromExecutionInfo) {
        if (!this.prepareStrengthProvider(fromState)) {
            fromResult.setPending("通貨属性・順位取得設定を確認してください", "設定エラー", ZIGZAG_MONITOR_ERROR);

            return false;
        }

        bool strengthReady = fromState.strengthProvider.load(fromResult.targetM5BarTime, fromExecutionInfo);
        // 増減履歴は参考表示だけに使い、現在順位の取得状態で判定を進める。
        fromResult.strength.capture(fromExecutionInfo, fromResult.targetM5BarTime);
        if (!strengthReady) {
            if (fromExecutionInfo.status == CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR) {
                fromResult.setPending("通貨順位の読み取りエラー（再確認待ち）", "順位エラー", ZIGZAG_MONITOR_ERROR);
            } else {
                fromResult.setPending("同じM5時刻の通貨順位の取得待ち", "順位待ち");
            }

            return false;
        }

        // データ取得中に別の監視足へ移った場合は、古い順位で確定させない。
        if (!ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, fromQuote)) {
            fromResult.setPending("取得中に足が更新されました", "足更新待ち");

            return false;
        }

        if (!fromResult.details.checkStrength(fromExecutionInfo)) {
            fromResult.rejectStrength();

            return false;
        }

        return true;
    }

    /**
     * 強弱を通過した銘柄だけ履歴と指標を準備し、分析直前に気配を再確認する。
     */
    bool prepareAnalysis(ZigZagElliotMonitorSymbolState &fromState, ZigZagElliotMonitorResult &fromResult,
            MqlTick &fromQuote) {
        if (!this.analysisReadiness.prepareHistory(fromState.symbolName)) {
            fromResult.setPending("MN1～" + MonitorFrame::label() + "の分析履歴の準備待ち", "履歴待ち");

            return false;
        }

        if (!fromState.prepareAnalysisResources()) {
            fromResult.setPending("分析資源の作成に失敗しました", "分析エラー", ZIGZAG_MONITOR_ERROR);

            return false;
        }

        string oscillatorWaitingMessage = "";
        if (!this.analysisReadiness.prepareOscillatorData(fromState.symbolName,
                fromState.oscillatorHandlePool, oscillatorWaitingMessage)) {
            fromResult.setPending(oscillatorWaitingMessage, "指標待ち");

            return false;
        }

        if (!ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, fromQuote)) {
            fromResult.setPending("分析開始時の気配・足更新待ち", "気配待ち");

            return false;
        }

        return true;
    }

    /**
     * 今回の結果を値で確定し、完了した監視足だけ処理済みにする。
     */
    bool finish(ZigZagElliotMonitorSymbolState &fromState,
            ZigZagElliotMonitorResult &fromResult) {
        fromResult.evaluatedAtSrv = TimeCurrent();
        fromResult.durationMs = (double)(GetMicrosecondCount() - this.evaluationStartedMicros) / 1000.0;
        fromState.evaluationState.complete(fromResult.completed, fromResult.barTime);

        return true;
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
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATOR_MQH
