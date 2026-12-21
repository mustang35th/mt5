//+------------------------------------------------------------------+
//|                               ZigZagElliotMonitorSymbolState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_SYMBOL_STATE_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_SYMBOL_STATE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotStrategyFactory.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Chart\ZigZagElliotMonitorChartStatus.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluationState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorStrengthProvider.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorTypes.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Signal\SignalCount.mqh>

/**
 * 1通貨の監視時刻、確定したシグナル回数と再利用する取得資源を所有する。
 */
class ZigZagElliotMonitorSymbolState : public CObject {
public:
    /** 接頭辞・接尾辞を除いた監視対象の通貨ペア名。 */
    string canonicalSymbolName;

    /** 口座で解決した実際の銘柄名。未解決の場合は空文字。 */
    string symbolName;

    /** M1の分析対象。 */
    MarketContext marketContext;

    /** 初回または再開後の確認が完了した場合true。 */
    bool baselineReady;

    /** 対象M1・固定M5・再試行期限・処理済み足。 */
    ZigZagElliotMonitorEvaluationState evaluationState;

    /** 最後に確認を開始した時点の共通サーバーM1枠。進捗表示専用。 */
    datetime lastAttemptBarTime;

    /** 一覧に保持する直近の判定結果。 */
    ZigZagElliotMonitorResult result;

    /** 最後にエントリー成立を確認したサーバー時刻。 */
    datetime lastEntryTime;

    /** 最後に記録した成立シグナルの売買方向。 */
    bool lastEntryIsBuy;

    /** 条件判定と分離したチャート表示状態。 */
    ZigZagElliotMonitorChartStatus chartStatus;

    /** 表示内容が変化し、可視行へ反映する必要がある場合true。 */
    bool displayDirty;

    /** 入力の整合確認を通過した判定だけを数える所有インスタンス。 */
    SignalCount *signalCount;

    /** この通貨の現在順位・増減履歴を再利用する所有インスタンス。 */
    ZigZagElliotMonitorStrengthProvider *strengthProvider;

    /** 必要になった通貨だけに作成する分析ハンドル。 */
    OscillatorHandlePool *oscillatorHandlePool;

    /** 同じ通貨で再利用する元分析。評価終了後は波動結果を保持しない。 */
    ElliotAll *analysis;

    /** 同じ通貨で再利用するM1判定。補正結果と借用参照は評価終了時に解除する。 */
    ExpertAdvisorMTF_3in3 *strategy;

    /**
     * 通貨ごとの状態を準備する。履歴とハンドルは最初の評価時に作成する。
     *
     * @param fromCanonicalSymbolName 正規通貨ペア名。
     * @param fromSymbolName 解決済み銘柄名。
     */
    ZigZagElliotMonitorSymbolState(const string fromCanonicalSymbolName,
            const string fromSymbolName) {
        this.canonicalSymbolName = fromCanonicalSymbolName;
        this.symbolName = fromSymbolName;
        this.marketContext.setTimeFrame(PERIOD_M1);
        if (fromSymbolName != "") {
            this.marketContext.setSymbolName(fromSymbolName);
        }

        this.baselineReady = false;
        this.evaluationState.reset();
        this.lastAttemptBarTime = 0;
        this.result.reset();
        this.lastEntryTime = 0;
        this.lastEntryIsBuy = false;
        this.chartStatus.set(ZIGZAG_MONITOR_CHART_NONE);
        this.displayDirty = true;
        this.signalCount = NULL;
        this.strengthProvider = NULL;
        this.oscillatorHandlePool = NULL;
        this.analysis = NULL;
        this.strategy = NULL;
    }

    /**
     * 通貨ごとに所有する資源だけを解放する。
     */
    ~ZigZagElliotMonitorSymbolState() {
        if (this.signalCount != NULL) {
            delete this.signalCount;
            this.signalCount = NULL;
        }

        this.releaseAnalysisResources();
    }

    /**
     * 条件候補に限って通貨別の回数管理とハンドルを生成する。
     */
    bool prepareAnalysisResources() {
        if (this.signalCount == NULL) {
            this.signalCount = new SignalCount(this.marketContext);
        }

        if (this.oscillatorHandlePool == NULL) {
            this.oscillatorHandlePool = new OscillatorHandlePool(this.marketContext);
            if (this.oscillatorHandlePool != NULL) {
                this.oscillatorHandlePool.setTimeframesFromMn1To();
            }
        }

        return this.signalCount != NULL && this.oscillatorHandlePool != NULL;
    }

    /**
     * 分析の直前に元分析と通常版共通のM1判定を準備する。監視用の矢印は描画しない。
     * 一部の生成に失敗した場合は次回不足分だけ再作成する。
     */
    bool prepareAnalysisObjects(const ZigZagElliotConfig &fromEntryConfig) {
        if (this.analysis == NULL) {
            this.analysis = new ElliotAll(this.marketContext);
        }

        if (this.strategy == NULL) {
            this.strategy = ZigZagElliotStrategyFactory::createM1(this.marketContext, fromEntryConfig, false);
        }

        return this.analysis != NULL && this.strategy != NULL;
    }

    /**
     * 対象から外れた通貨の重い取得資源だけを解放する。
     * シグナル回数・直近成立・表示結果は保持し、次の対象参加時に資源を再作成する。
     */
    void releaseAnalysisResources() {
        if (this.strategy != NULL) {
            delete this.strategy;
            this.strategy = NULL;
        }

        if (this.analysis != NULL) {
            delete this.analysis;
            this.analysis = NULL;
        }

        if (this.strengthProvider != NULL) {
            delete this.strengthProvider;
            this.strengthProvider = NULL;
        }

        if (this.oscillatorHandlePool != NULL) {
            delete this.oscillatorHandlePool;
            this.oscillatorHandlePool = NULL;
        }
    }

    /**
     * 再利用する外側のオブジェクトを保持し、補正分析・元波動・借用参照を順に解除する。
     */
    void clearAnalysisResults() {
        if (this.strategy != NULL) {
            this.strategy.resetForAnalysis();
        }

        if (this.analysis != NULL) {
            this.analysis.resetForAnalysis();
        }
    }

    /**
     * 現在足を再確認できる状態へ戻し、シグナル回数と直近成立の記録は維持する。
     */
    void resetForMonitoring() {
        this.displayDirty = true;
        this.baselineReady = false;
        this.evaluationState.reset();
        this.lastAttemptBarTime = 0;
        this.result.reset();
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_SYMBOL_STATE_MQH
