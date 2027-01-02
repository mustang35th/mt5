//+------------------------------------------------------------------+
//|                            ZigZagElliotMonitorAnalysisRunner.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_RUNNER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_RUNNER_MQH

#include <Mstng\Elliot\Decision\H1RangeWarningAnalyzer.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotDecisionLog.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ZigZagElliotAnalysisInputs.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluationGuard.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorResultBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 準備が整った通貨の波動分析と監視足の判定を実行し、安定した判定だけ回数へ反映する。
 */
class ZigZagElliotMonitorAnalysisRunner {
public:
    /**
     * 通貨ごとの元分析・判定オブジェクトを再利用し、同じ足の結果だけ採用する。
     * 結果の値コピー後は補正分析・波動結果と借用参照を破棄する。
     */
    static void evaluateAnalysis(ZigZagElliotMonitorSymbolState &fromState,
            CurrencyStrengthExecutionInfo &fromExecutionInfo, const MqlTick &fromQuote,
            const ZigZagElliotMonitorConfig &fromConfig, ZigZagElliotMonitorResult &fromResult) {
        if (!fromState.prepareAnalysisObjects(fromConfig.entryConfig)) {
            fromState.clearAnalysisResults();
            fromResult.status = ZIGZAG_MONITOR_ERROR;
            fromResult.message = MonitorFrame::label() + "判定の作成に失敗しました";
            fromResult.shortMessage = "分析エラー";

            return;
        }

        ElliotAll *original = fromState.analysis;
        ExpertAdvisorMTF_3in3 *strategy = fromState.strategy;
        ZigZagElliotAnalysisInputs::configure(original, true, ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame(),
            fromState.oscillatorHandlePool, fromConfig.entryConfig.h1DisplayWaveEntryLimitEnabled,
            fromConfig.entryConfig.currencyStrengthEnabled && fromConfig.entryConfig.currencyStrengthEntryFilterEnabled);
        ZigZagElliotAnalysisInputs::applyExecutionInfo(original, fromExecutionInfo, fromConfig.retrySeconds);
        original.isSendMail = false;
        original.isMailValidationFileEnabled = false;

        ZigZagElliotJudgmentResult judgment;
        if (!original.analyze(fromQuote) || !judgment.captureSource(original)) {
            fromResult.message = "波動・オシレーターの分析準備待ち";
            fromResult.shortMessage = "分析待ち";
        } else if (!ZigZagElliotMonitorEvaluationGuard::isEvaluationStable(fromState, original)) {
            fromResult.message = "分析対象の足・気配の再確認待ち";
            fromResult.shortMessage = "再確認待ち";
        } else {
            SignalCount provisionalCount(fromState.marketContext);
            strategy.analyze(original, GetPointer(provisionalCount), ZZE_ENTRY_SIGNAL_COUNT, EA_CSV_DISABLED);
            judgment.capture(strategy);

            // 補正再分析も終了してから確認し、破棄する評価は本物の回数を消費しない。
            if (!ZigZagElliotMonitorEvaluationGuard::isEvaluationStable(fromState, original)) {
                fromResult.message = "判定中の足交代・気配不足（再確認待ち）";
                fromResult.shortMessage = "再確認待ち";
            } else if (judgment.pending) {
                fromResult.status = ZIGZAG_MONITOR_WAITING;
                fromResult.completed = false;
                fromResult.message = "補正分析の準備待ち（再確認します）";
                fromResult.shortMessage = "補正待ち";
            } else {
                ZigZagElliotMonitorResultBuilder::captureJudgment(original, judgment,
                    fromExecutionInfo, fromResult);
                if (judgment.result.isJudge) {
                    int signalCount = fromState.signalCount.addCount(judgment.signalTime, judgment.signalIsBuy);
                    ZigZagElliotMonitorResultBuilder::applySignalCount(strategy, judgment.result, signalCount, fromResult);
                    if (fromResult.status == ZIGZAG_MONITOR_ENTRY) {
                        // 同じ採用波の判定結果を優先し、閾値・方向が異なる場合だけ再計算する。
                        H1RangeWarning settings;
                        settings.enabled = true;
                        settings.mode = MonitorFrame::rangeMode();
                        H1RangeWarning range;
                        H1RangeWarningAnalyzer::buildForNotification(judgment.selected, judgment.signalIsBuy,
                            judgment.entryRange, settings, range);
                        fromResult.priority.capture(range);
                    }
                } else {
                    // 仮回数ではなく、通貨ごとの確定回数で消費済みシグナルを除外する。
                    judgment.capturePreparation(strategy, fromState.signalCount);
                    ZigZagElliotMonitorResultBuilder::applyPreparation(judgment.preparationDirection, fromResult);
                }

                if (fromConfig.entryConfig.decisionLogEnabled) {
                    ZigZagElliotDecisionLog::write("Monitor", original, judgment,
                        fromResult.details.signalCount, fromResult.status == ZIGZAG_MONITOR_ENTRY);
                }
            }

            // ローカルの仮回数管理がスコープを抜ける前に借用参照を解除する。
            fromState.clearAnalysisResults();

            return;
        }

        fromState.clearAnalysisResults();
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_RUNNER_MQH
