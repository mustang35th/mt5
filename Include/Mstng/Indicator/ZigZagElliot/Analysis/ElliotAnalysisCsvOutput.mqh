//+------------------------------------------------------------------+
//|                                      ElliotAnalysisCsvOutput.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_CSV_OUTPUT_MQH
#define MSTNG_ELLIOT_ANALYSIS_CSV_OUTPUT_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotAllFile.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版のテスター分析CSVの出力範囲とファイルの開閉を管理する。
 * 分析結果とロガーは呼出時だけ参照する。
 */
class ElliotAnalysisCsvOutput {
public:
    /**
     * 未出力の状態で初期化する。
     */
    ElliotAnalysisCsvOutput() {
        this.fileInitialized = false;
        this.logStartTimeFrame = PERIOD_D1;
    }

    /**
     * 未解放の出力ファイルを閉じる。
     */
    ~ElliotAnalysisCsvOutput() {
        this.close();
    }

    /**
     * テスターで出力が有効なときだけ一度開く。週足・月足は月足から出力する。
     */
    bool initializeOutput(MarketContext &fromMarketContext, const bool fromTimerMode,
            const bool fromEnabled, Logger &fromLogger) {
        if (fromTimerMode || !fromEnabled || this.fileInitialized) {
            return true;
        }

        this.logStartTimeFrame = PERIOD_D1;
        if (fromMarketContext.timeFrame == PERIOD_W1 || fromMarketContext.timeFrame == PERIOD_MN1) {
            this.logStartTimeFrame = PERIOD_MN1;
        }

        return this.openFile(fromMarketContext, fromLogger);
    }

    /**
     * 初期化済みの場合のみ、分析に成功した足のCSVを書き込む。
     * 書込に失敗した場合は明示的に再初期化されるまで出力を停止する。
     */
    bool writeCsv(ElliotAll *fromAnalysis, const ENUM_TIMEFRAMES fromTimeFrame, Logger &fromLogger) {
        if (!this.fileInitialized) {
            return true;
        }

        if (fromAnalysis == NULL || !fromAnalysis.isAnalysisSucceeded) {
            return false;
        }

        string csvText = fromAnalysis.getCsv(
            true,
            this.logStartTimeFrame
        );

        if (!this.elliotAllFile.writeCsvTextValue(
                csvText,
                this.logStartTimeFrame,
                fromTimeFrame)) {
            fromLogger.error(
                __FUNCTION__,
                "ElliotAll CSV write failed"
            );
            this.close();

            return false;
        }

        return true;
    }

    /**
     * 初期化済みのファイルを一度だけ閉じる。
     */
    void close() {
        if (this.fileInitialized) {
            this.elliotAllFile.close();
            this.fileInitialized = false;
        }
    }

private:
    /** テスター用Elliott分析CSV。 */
    ElliotAllFile elliotAllFile;

    /** CSV初期化済みの場合true。 */
    bool fileInitialized;

    /** CSV出力開始時間足。 */
    ENUM_TIMEFRAMES logStartTimeFrame;

    /**
     * テスター用Elliott分析CSVを初期化する。
     *
     * @return 初期化に成功した場合true
     */
    bool openFile(MarketContext &fromMarketContext, Logger &fromLogger) {
        this.elliotAllFile.setupMultiTimeFrameSameFolder(
            "Logs\\ElliotAllStochasticMainOrderTrade",
            fromMarketContext,
            this.logStartTimeFrame,
            true,
            ",",
            true,
            true,
            CSV_FILE_WRITE_MODE_OVERWRITE
        );

        if (!this.elliotAllFile.initializeMultiTimeFrame(
                this.logStartTimeFrame,
                fromMarketContext.timeFrame)) {
            fromLogger.error(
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

#endif // MSTNG_ELLIOT_ANALYSIS_CSV_OUTPUT_MQH
