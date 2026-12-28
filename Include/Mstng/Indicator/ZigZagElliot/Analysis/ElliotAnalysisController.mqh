//+------------------------------------------------------------------+
//|                                     ElliotAnalysisController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_ANALYSIS_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_ANALYSIS_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisCsvOutput.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisResultStore.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * Elliott分析結果、オシレーターハンドルおよび分析CSVを管理するクラス。
 */
class ElliotAnalysisController {
public:
    /**
     * 保持リソースを初期化する。
     */
    ElliotAnalysisController() {
        this.oscillatorHandlePool = NULL;
        this.timerMode = true;
        this.analysisStartTimeFrame =
            ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame();
        this.mailValidationFileEnabled = false;
        this.h1DisplayWaveEntryLimitEnabled = false;
        this.currencyStrengthEntryFilterEnabled = false;
        this.testerAnalysisCsvEnabled = false;
    }

    /**
     * 保持リソースを解放する。
     */
    ~ElliotAnalysisController() {
        this.destroy();
    }

    /**
     * 分析用ハンドルとテスター用CSVを初期化する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromConfig インジケータ設定
     * @param fromTimerMode タイマー実行の場合true
     * @return 初期化に成功した場合true
     */
    bool initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig,
        bool fromTimerMode
    ) {
        this.destroy();

        this.marketContext = fromMarketContext;
        this.timerMode = fromTimerMode;
        this.testerAnalysisCsvEnabled = fromConfig.testerAnalysisCsvEnabled;
        this.analysisStartTimeFrame =
            ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame();

        this.mailValidationFileEnabled =
            fromConfig.mailValidationFileEnabled;
        this.h1DisplayWaveEntryLimitEnabled =
            fromConfig.h1DisplayWaveEntryLimitEnabled;
        this.currencyStrengthEntryFilterEnabled =
            fromConfig.currencyStrengthEnabled
                && fromConfig.currencyStrengthEntryFilterEnabled;
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        this.oscillatorHandlePool =
            new OscillatorHandlePool(this.marketContext);

        if (this.oscillatorHandlePool == NULL) {
            this.logger.error(
                __FUNCTION__,
                "oscillator handle pool allocation failed"
            );

            return false;
        }

        if (this.analysisStartTimeFrame == PERIOD_MN1) {
            this.oscillatorHandlePool.setTimeframesFromMn1To();
        } else {
            this.oscillatorHandlePool.setTimeframesFromD1To();
        }

        return true;
    }

    /**
     * チャートの比較中は判定時の元波動を上書きしない。
     */
    void retainJudgmentOriginal() { this.results.retainJudgmentOriginal(); }

    /**
     * 比較が終了した足の元波動を解放する。
     */
    void releaseJudgmentOriginal() { this.results.releaseJudgmentOriginal(); }

    /**
     * 分析に失敗しても表示範囲を更新できる直前の成功結果がある場合true。
     */
    bool canHoldChartResult() {
        return this.results.canHoldChartResult();
    }

    /**
     * 画面変更と分析が重なった回だけ、再分析による初期化から直前の成功結果を保護する。
     */
    void holdChartResult() {
        this.results.holdChartResult();
    }

    /**
     * 新しい描画が済めば旧結果を解放し、未描画なら失敗した分析を破棄して旧結果に戻す。
     */
    void finishChartResult(const bool fromDrawn) {
        this.results.finishChartResult(fromDrawn);
    }

    /**
     * 統合分析と時間足管理の領域を再利用し、全時間足のElliott分析結果を更新する。
     *
     * @param fromExecutionInfo 通貨強弱実行情報
     * @param fromTimerSeconds 分析実行間隔秒
     * @return 分析に成功した場合true
     */
    bool analyze(
        CurrencyStrengthExecutionInfo &fromExecutionInfo,
        int fromTimerSeconds
    ) {
        ElliotAll *analysis = this.results.prepareElliotAll(this.marketContext);
        if (analysis == NULL) {
            this.logger.error(
                __FUNCTION__,
                "ElliotAll allocation failed"
            );

            return false;
        }

        this.configureAnalysis(analysis);
        this.applyExecutionInfo(analysis, fromExecutionInfo, fromTimerSeconds);
        analysis.analyze();

        return analysis.isAnalysisSucceeded;
    }

    /**
     * 最新のElliott分析結果を取得する。
     *
     * 返却ポインタは非所有参照であり、呼び出し側では解放しない。
     *
     * @return Elliott分析結果
     */
    ElliotAll *getElliotAll() {
        return this.results.getElliotAll();
    }

    /**
     * オシレーターハンドルプールを取得する。
     *
     * 返却ポインタは非所有参照であり、呼び出し側では解放しない。
     *
     * @return オシレーターハンドルプール
     */
    OscillatorHandlePool *getOscillatorHandlePool() {
        return this.oscillatorHandlePool;
    }

    /**
     * テスター用Elliott分析CSVを初期化する。
     *
     * @return 初期化に成功した場合true
     */
    bool initializeOutput() {
        return this.csvOutput.initializeOutput(this.marketContext, this.timerMode, this.testerAnalysisCsvEnabled,
            this.logger);
    }

    /**
     * テスター用Elliott分析CSVへ最新結果を書き込む。
     *
     * @return 書き込みに成功した場合true
     */
    bool writeCsv() {
        return this.csvOutput.writeCsv(this.results.getElliotAll(), this.marketContext.timeFrame, this.logger);
    }

    /**
     * 分析結果、CSVおよびハンドルプールを解放する。
     */
    void destroy() {
        this.results.clear();
        this.csvOutput.close();

        if (this.oscillatorHandlePool != NULL) {
            delete this.oscillatorHandlePool;
            this.oscillatorHandlePool = NULL;
        }
    }

private:
    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** ロガー。 */
    Logger logger;

    /** オシレーターハンドルプール。 */
    OscillatorHandlePool *oscillatorHandlePool;

    /** 分析領域と直前の成功結果の所有元。 */
    ElliotAnalysisResultStore results;

    /** テスター用Elliott分析CSV。 */
    ElliotAnalysisCsvOutput csvOutput;

    /** タイマー実行の場合true。 */
    bool timerMode;

    /** Elliott分析開始時間足。 */
    ENUM_TIMEFRAMES analysisStartTimeFrame;

    /** Mail内容を検証用ファイルへ出力する場合true。 */
    bool mailValidationFileEnabled;

    /** H1表示波ごとのエントリー回数制限を使用する場合true。 */
    bool h1DisplayWaveEntryLimitEnabled;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool currencyStrengthEntryFilterEnabled;

    /** テスターでElliott分析CSVを出力する場合true。 */
    bool testerAnalysisCsvEnabled;

    /**
     * 新規作成時と再利用時に共通の分析設定と借用ハンドルを反映する。
     */
    void configureAnalysis(ElliotAll &fromAnalysis) {
        fromAnalysis.isTimer = this.timerMode;
        fromAnalysis.deferHorizontalPoints = this.timerMode;
        fromAnalysis.reusePastSegments = this.timerMode;
        fromAnalysis.setAnalysisStartTimeFrame(
            this.analysisStartTimeFrame
        );
        fromAnalysis.isMailValidationFileEnabled =
            this.mailValidationFileEnabled;
        fromAnalysis.isH1DisplayWaveEntryLimitEnabled =
            this.h1DisplayWaveEntryLimitEnabled;
        fromAnalysis.isCurrencyStrengthEntryFilterEnabled =
            this.currencyStrengthEntryFilterEnabled;
        fromAnalysis.setOscillatorHandlePool(
            this.oscillatorHandlePool
        );
    }

    /**
     * 今回取得した順位と分析間隔を分析前に固定する。
     */
    void applyExecutionInfo(ElliotAll &fromAnalysis, CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const int fromTimerSeconds) {
        fromAnalysis.setCurrencyStrengthExecutionInfo(
            fromExecutionInfo
        );
        fromAnalysis.timerSeconds = fromTimerSeconds;
        fromAnalysis.isSendMail = true;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_ANALYSIS_CONTROLLER_MQH
