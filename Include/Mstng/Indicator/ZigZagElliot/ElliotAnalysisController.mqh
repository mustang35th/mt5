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
#include <Mstng\Elliot\ElliotAllFile.mqh>
#include <Mstng\Elliot\ZigZagElliotAnalysisProfile.mqh>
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
        this.elliotAll = NULL;
        this.heldChartResult = NULL;
        this.timerMode = true;
        this.analysisStartTimeFrame =
            ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame();
        this.mailValidationFileEnabled = false;
        this.h1DisplayWaveEntryLimitEnabled = false;
        this.currencyStrengthEntryFilterEnabled = false;
        this.testerAnalysisCsvEnabled = false;
        this.fileInitialized = false;
        this.logStartTimeFrame = PERIOD_D1;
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
        this.logStartTimeFrame = PERIOD_D1;

        if (!this.timerMode
                && (this.marketContext.timeFrame == PERIOD_W1
                    || this.marketContext.timeFrame == PERIOD_MN1)) {
            this.logStartTimeFrame = PERIOD_MN1;
        }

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
     * 分析に失敗しても表示範囲を更新できる直前の成功結果がある場合true。
     */
    bool canHoldChartResult() {
        return this.heldChartResult == NULL && this.elliotAll != NULL && this.elliotAll.isAnalysisSucceeded;
    }

    /**
     * 画面変更と分析が重なった回だけ、再分析による初期化から直前の成功結果を保護する。
     */
    void holdChartResult() {
        if (this.canHoldChartResult()) {
            this.heldChartResult = this.elliotAll;
            this.elliotAll = NULL;
        }
    }

    /**
     * 新しい描画が済めば旧結果を解放し、未描画なら失敗した分析を破棄して旧結果に戻す。
     */
    void finishChartResult(const bool fromDrawn) {
        if (this.heldChartResult == NULL) {
            return;
        }

        if (fromDrawn) {
            delete this.heldChartResult;
        } else {
            if (this.elliotAll != NULL) {
                delete this.elliotAll;
            }

            this.elliotAll = this.heldChartResult;
        }

        this.heldChartResult = NULL;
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
        if (!this.prepareElliotAll()) {
            this.logger.error(
                __FUNCTION__,
                "ElliotAll allocation failed"
            );

            return false;
        }

        this.configureAnalysis(this.elliotAll);
        this.applyExecutionInfo(this.elliotAll, fromExecutionInfo, fromTimerSeconds);
        this.elliotAll.analyze();

        return this.elliotAll.isAnalysisSucceeded;
    }

    /**
     * 最新のElliott分析結果を取得する。
     *
     * 返却ポインタは非所有参照であり、呼び出し側では解放しない。
     *
     * @return Elliott分析結果
     */
    ElliotAll *getElliotAll() {
        return this.elliotAll;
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
        if (this.timerMode || !this.testerAnalysisCsvEnabled || this.fileInitialized) {
            return true;
        }

        return this.openFile();
    }

    /**
     * テスター用Elliott分析CSVへ最新結果を書き込む。
     *
     * @return 書き込みに成功した場合true
     */
    bool writeCsv() {
        if (this.timerMode || !this.testerAnalysisCsvEnabled || !this.fileInitialized) {
            return true;
        }

        if (this.elliotAll == NULL
                || !this.elliotAll.isAnalysisSucceeded) {
            return false;
        }

        string csvText = this.elliotAll.getCsv(
            true,
            this.logStartTimeFrame
        );

        if (!this.elliotAllFile.writeCsvTextValue(
                csvText,
                this.logStartTimeFrame,
                this.marketContext.timeFrame)) {
            this.logger.error(
                __FUNCTION__,
                "ElliotAll CSV write failed"
            );
            this.elliotAllFile.close();
            this.fileInitialized = false;

            return false;
        }

        return true;
    }

    /**
     * 分析結果、CSVおよびハンドルプールを解放する。
     */
    void destroy() {
        this.finishChartResult(true);
        if (this.elliotAll != NULL) {
            delete this.elliotAll;
            this.elliotAll = NULL;
        }

        if (this.fileInitialized) {
            this.elliotAllFile.close();
            this.fileInitialized = false;
        }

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

    /** 最新のElliott分析結果。 */
    ElliotAll *elliotAll;

    /** 画面変更を保留した分析中だけ所有する直前の成功結果。 */
    ElliotAll *heldChartResult;

    /** テスター用Elliott分析CSV。 */
    ElliotAllFile elliotAllFile;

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

    /** CSV初期化済みの場合true。 */
    bool fileInitialized;

    /** CSV出力開始時間足。 */
    ENUM_TIMEFRAMES logStartTimeFrame;

    /**
     * 初回だけ分析領域を作成し、再利用時は前回の分析結果を消去する。
     */
    bool prepareElliotAll() {
        if (this.elliotAll == NULL) {
            this.elliotAll = new ElliotAll(this.marketContext);
        } else {
            this.elliotAll.resetForAnalysis();
        }

        return this.elliotAll != NULL;
    }

    /**
     * 新規作成時と再利用時に共通の分析設定と借用ハンドルを反映する。
     */
    void configureAnalysis(ElliotAll &fromAnalysis) {
        fromAnalysis.isTimer = this.timerMode;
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

    /**
     * テスター用Elliott分析CSVを初期化する。
     *
     * @return 初期化に成功した場合true
     */
    bool openFile() {
        this.elliotAllFile.setupMultiTimeFrameSameFolder(
            "Logs\\ElliotAllStochasticMainOrderTrade",
            this.marketContext,
            this.logStartTimeFrame,
            true,
            ",",
            true,
            true,
            CSV_FILE_WRITE_MODE_OVERWRITE
        );

        if (!this.elliotAllFile.initializeMultiTimeFrame(
                this.logStartTimeFrame,
                this.marketContext.timeFrame)) {
            this.logger.error(
                __FUNCTION__,
                "ElliotAll CSV initialize failed"
            );
            this.elliotAllFile.close();

            return false;
        }

        this.fileInitialized = true;

        return true;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_ANALYSIS_CONTROLLER_MQH
