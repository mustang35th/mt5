//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Entity\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Draw\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\DrawZigZagElliotLiveAlertTooltip.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3Config.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3Factory.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M1Indicator.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M5Indicator.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3AlertCsvWriter.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3M5Policy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertSignalRestorer.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotCorrectionRecorder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotLiveComparisonBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Signal\SignalCount.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 今回のM1アラート判定からチャート背景へ渡す表示状態。
 */
struct M1EntryBackgroundResult {
    /** 買い方向の場合true。 */
    bool isBuy;

    /** ZigZag確定またはGMMAの成立を待つ場合true。 */
    bool isPreparing;

    /** 今回のM1足に新規ENTRYが発生した場合true。 */
    bool isEntry;
};

/**
 * MTF_3in3アラート判定、シグナル回数および検証CSVを管理するクラス。
 */
class Mtf3In3AlertController {
public:
    /**
     * 保持リソースを初期化する。
     */
    Mtf3In3AlertController() {
        this.testerProgress = NULL;
        this.expertAdvisorMtf3In3 = NULL;
        this.signalCount = NULL;
        this.alertCsvEnabled = true;
        this.databaseContext = NULL;
        this.databaseReady = false;
        this.snapshotWriter.reset();
        ZeroMemory(this.databaseRun);
    }

    /**
     * 保持リソースを解放する。
     */
    ~Mtf3In3AlertController() {
        this.destroy();
    }

    /**
     * 市場コンテキストとアラート出力設定を使用して初期化する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromConfig ZigZagElliot設定
     * @return 初期化に成功した場合true
     */
    bool initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig
    ) {
        this.destroy();

        this.marketContext = fromMarketContext;
        this.config = fromConfig;
        if (this.marketContext.timeFrame == PERIOD_H1
                || this.marketContext.timeFrame == PERIOD_M15) {
            this.config.applyH1EntryPolicy();
        }
        this.alertCsvEnabled = fromConfig.mtf3In3AlertCsvEnabled;
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        this.signalCount = new SignalCount(this.marketContext);

        if (this.signalCount == NULL) {
            this.logger.error(
                __FUNCTION__,
                "signal count allocation failed"
            );

            return false;
        }

        ExpertAdvisorMtf3In3Config strategyConfig;
        strategyConfig.isDrawArrow = true;
        strategyConfig.h1W1ConfirmationMode = this.config.h1W1ConfirmationMode;
        strategyConfig.h1DirectionAlignmentMode = this.config.h1DirectionAlignmentMode;
        strategyConfig.h1Ema200ConfirmationMode = this.config.h1Ema200ConfirmationMode;
        strategyConfig.h1DirectionCorrectionEnabled = this.config.h1DirectionCorrectionEnabled;
        strategyConfig.m15H4MaxFibonacciExpansionPercent = this.config.m15H4MaxFibonacciExpansionPercent;
        strategyConfig.m15H1MaxFibonacciExpansionPercent = this.config.m15H1MaxFibonacciExpansionPercent;
        strategyConfig.h1Mn1AndW1Ema200Required = this.config.h1Mn1AndW1Ema200Required;
        strategyConfig.h1H4WaveRestrictionEnabled = this.config.h1H4WaveRestrictionEnabled;
        strategyConfig.m5Mn1AndW1Ema200Required = this.config.m5Mn1AndW1Ema200Required;
        strategyConfig.m5D1ToM5EntryPolicyEnabled = this.config.m5D1ToM5EntryPolicyEnabled;
        strategyConfig.m5CurrencyStrengthMinimumRankDifference = this.config.m5CurrencyStrengthMinimumRankDifference;
        strategyConfig.m15CurrencyEma200DistanceEnabled = this.config.m15CurrencyEma200DistanceEnabled;
        strategyConfig.m15LongMediumCurrencyStrengthEnabled = this.config.m15LongMediumCurrencyStrengthEnabled;
        strategyConfig.m1M5AndM1WavePolicyEnabled = this.marketContext.timeFrame == PERIOD_M1;
        strategyConfig.m1DirectionCorrectionEnabled = this.config.m1DirectionCorrectionEnabled;

        if (this.marketContext.timeFrame == PERIOD_M5 && this.config.m5D1ToM5EntryPolicyEnabled) {
            Mtf3In3M5Policy::apply(strategyConfig, true, this.config.m5CurrencyStrengthMinimumRankDifference);
            this.expertAdvisorMtf3In3 = new ExpertAdvisorMtf3In3M5Indicator(
                this.marketContext, strategyConfig.isDrawArrow);
        } else if (this.marketContext.timeFrame == PERIOD_M1) {
            this.expertAdvisorMtf3In3 = new ExpertAdvisorMtf3In3M1Indicator(
                this.marketContext, strategyConfig.isDrawArrow, strategyConfig.m1DirectionCorrectionEnabled, false);
        } else {
            this.expertAdvisorMtf3In3 = ExpertAdvisorMtf3In3Factory::create(
                this.marketContext, strategyConfig);
        }

        if (this.expertAdvisorMtf3In3 == NULL) {
            this.logger.error(
                __FUNCTION__,
                "MTF_3in3 expert advisor allocation failed"
            );
            delete this.signalCount;
            this.signalCount = NULL;

            return false;
        }

        this.expertAdvisorMtf3In3.setH1RangeWarningPreparationEnabled(true);
        this.snapshotWriter.initialize(this.marketContext, this.config.mtf3In3AlertTesterSaveStartTime);
        this.initializeDatabase();
        this.correctionRecorder.initialize(this.config, this.marketContext);

        return true;
    }

    /**
     * 呼び出し元が所有するテスター進捗へ保存成功を通知する。
     */
    void setTesterProgress(ZigZagElliotTesterProgress *fromProgress) { this.testerProgress = fromProgress; }

    /**
     * 同じ分析更新で取得した表示用レートを渡す。H1値幅注意OFFでもJPY列を保持する。
     */
    void setPanelJpyConversion(const JpyPipConversion &fromConversion) { this.panelConversion = fromConversion; }

    /**
     * 同じ銘柄・時間足・対象足の比較値だけを現在パネルへコピーする。
     * 足内の最新分析とは時刻が異なり得るため、元・補正後の組を丸ごと返す。
     */
    void copyPanelComparison(ElliotAll *fromCurrent, ElliotPanelComparisonData &fromData) {
        fromData.clear();
        if (fromCurrent == NULL || !fromCurrent.isAnalysisSucceeded || fromCurrent.elliotCurrent == NULL
                || this.panelComparison.symbolName != fromCurrent.marketContext.symbolName
                || this.panelComparison.timeFrame != fromCurrent.marketContext.timeFrame
                || this.panelComparison.barTime <= 0
                || this.panelComparison.barTime != fromCurrent.elliotCurrent.currentOhlcBarTime) {
            return;
        }

        fromData = this.panelComparison;
    }

    /**
     * 通常分析失敗時に古い比較値を失効させる。
     */
    void clearPanelComparison() { this.panelComparison.clear(); }

    /**
     * MTF_3in3アラートを分析し、必要に応じて検証CSVを出力する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromShowM1Background M1の背景を表示する場合true。
     * @return 同じ判定で決まったM1の背景表示状態。
     */
    M1EntryBackgroundResult execute(ElliotAll *fromElliotAll, const bool fromShowM1Background = false) {
        this.panelComparison.clear();
        M1EntryBackgroundResult background = {};
        if (!this.canAnalyze(fromElliotAll)) {
            return background;
        }

        ZigZagPoint *sourceSignalPoint = fromElliotAll.elliotCurrent.getLatestPoint2();
        if (sourceSignalPoint == NULL || !this.restoreAlertSignalCount(
                sourceSignalPoint.barTime, fromElliotAll.elliotCurrent.isBuy)) {
            return background;
        }

        this.prepareH1RangeWarning(fromElliotAll);
        this.expertAdvisorMtf3In3.analyze(fromElliotAll, this.signalCount);

        // アラート未成立でも、同じ判定時点の比較と補正記録を残す。
        ZigZagElliotLiveComparisonBuilder::build(fromElliotAll, this.expertAdvisorMtf3In3,
            this.config, this.panelConversion, this.panelComparison);
        this.correctionRecorder.capture(fromElliotAll, this.expertAdvisorMtf3In3, this.panelComparison);

        bool isDatabaseSaveAllowed = this.snapshotWriter.isSaveAllowed(fromElliotAll,
            this.config.mtf3In3AlertDatabaseEnabled, this.databaseReady);

        if (!this.expertAdvisorMtf3In3.isAlert) {
            if (fromShowM1Background) {
                int direction = this.expertAdvisorMtf3In3.getM1BackgroundPreparationDirection();
                background.isPreparing = direction != 0;
                background.isBuy = direction > 0;
            }

            return background;
        }

        Mtf3In3AlertResult alertResult =
            this.expertAdvisorMtf3In3.getAlertResult();

        if (fromShowM1Background) {
            background.isEntry = alertResult.isEntry;
            background.isBuy = alertResult.isBuy;
        }

        this.drawAlert(fromElliotAll, alertResult, __FUNCTION__);

        if (isDatabaseSaveAllowed) {
            this.snapshotWriter.save(fromElliotAll, alertResult, this.expertAdvisorMtf3In3,
                fromElliotAll.h1RangeWarning, this.databaseRun, this.databaseContext, this.testerProgress);
        }

        if (this.alertCsvEnabled) {
            this.writeAlertCsv(fromElliotAll, alertResult, __FUNCTION__);
        }

        return background;
    }

    /**
     * シグナル回数とMTF_3in3固定描画オブジェクトを解放する。
     */
    void destroy() {
        this.correctionRecorder.close();
        this.panelComparison.clear();
        this.panelConversion.clear();
        this.testerProgress = NULL;
        this.releaseDatabase();
        this.signalRestorer.reset();
        DrawZigZagElliotEntryLines::clear();

        if (this.expertAdvisorMtf3In3 != NULL) {
            delete this.expertAdvisorMtf3In3;
            this.expertAdvisorMtf3In3 = NULL;
        }

        if (this.signalCount != NULL) {
            delete this.signalCount;
            this.signalCount = NULL;
        }

        ObjectsDeleteAll(
            0,
            Constant::PREFIX_FIXED + "ArrowMTF_3in3",
            0,
            -1
        );
        ObjectsDeleteAll(
            0,
            Constant::PREFIX_FIXED + "TextMTF_3in3",
            0,
            -1
        );
    }

private:
    /** M5テスター専用の補正検証記録。 */
    ZigZagElliotCorrectionRecorder correctionRecorder;

    /** 最新の判定時点だけを保持する表示専用の元・補正後。 */
    ElliotPanelComparisonData panelComparison;

    /** 判定時の表示用JPY換算。警告・DB保存に渡すレートとは独立する。 */
    JpyPipConversion panelConversion;

    /** 呼び出し元が所有する進捗。保存判定には使用しない。 */
    ZigZagElliotTesterProgress *testerProgress;

    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** MTF_3in3外部戦略。 */
    ExpertAdvisorMTF_3in3 *expertAdvisorMtf3In3;

    /** ロガー。 */
    Logger logger;

    /** シグナル回数。 */
    SignalCount *signalCount;

    /** 保存済みアラート回数の復元と照合済みシグナルの管理。 */
    Mtf3In3AlertSignalRestorer signalRestorer;

    /** 検証CSVを出力する場合true。 */
    bool alertCsvEnabled;

    /** ZigZagElliot設定。 */
    ZigZagElliotConfig config;

    /** ZigZagElliotデータベース接続。 */
    ZigZagElliotAlertDatabaseContext *databaseContext;

    /** データベースへ保存済みの実行情報。 */
    ZigZagElliotAlertRunEntity databaseRun;

    /** データベースへ保存可能な場合true。 */
    bool databaseReady;

    /** 保存期間判定とスナップショット保存。DB接続はこのクラスが所有する。 */
    Mtf3In3AlertSnapshotWriter snapshotWriter;

    /**
     * シグナル回数を復元する前に、依存オブジェクトと分析結果を確認する。
     */
    bool canAnalyze(ElliotAll *fromElliotAll) {
        if (fromElliotAll == NULL || this.expertAdvisorMtf3In3 == NULL || this.signalCount == NULL) {
            return false;
        }

        return this.marketContext.timeFrame <= PERIOD_H1
            && fromElliotAll.isAnalysisSucceeded && fromElliotAll.elliotCurrent != NULL;
    }

    /**
     * 判定と通知に使うH1値幅注意の設定を準備する。表示用とは別に換算を取得する。
     */
    void prepareH1RangeWarning(ElliotAll *fromElliotAll) {
        fromElliotAll.h1RangeWarning.clear();
        fromElliotAll.h1RangeWarning.enabled = this.config.h1RangeWarningEnabled;
        fromElliotAll.h1RangeWarning.mode = this.config.h1RangeWarningMode;
        fromElliotAll.h1RangeWarning.threshold = this.config.h1RangeWarningJpyPips;
        if (this.config.h1RangeWarningEnabled) {
            JpyPipConversionCapture::capture(this.marketContext.symbolName, fromElliotAll.h1RangeWarning.conversion);
        }
    }

    /**
     * ENTRY縦線と対象時間足のツールチップを反映する。描画失敗時も保存へ進む。
     */
    void drawAlert(ElliotAll *fromElliotAll, const Mtf3In3AlertResult &fromResult, const string fromMethod) {
        if (this.config.entryVerticalLineEnabled && fromResult.isEntry) {
            if (!DrawZigZagElliotEntryLines::draw(this.marketContext,
                    fromElliotAll.elliotCurrent.currentOhlcBarTime,
                    fromElliotAll.tradeTimeInfo.serverTime,
                    fromElliotAll.tradeTimeInfo.jstTime, fromResult.isBuy)) {
                this.logger.error(fromMethod, "entry vertical line drawing failed");
            }
        }

        if (this.marketContext.timeFrame == PERIOD_M5 || this.marketContext.timeFrame == PERIOD_M15
                || this.marketContext.timeFrame == PERIOD_H1) {
            string objectName = Constant::PREFIX_FIXED + "TextMTF_3in3"
                + IntegerToString((int)fromElliotAll.elliotCurrent.currentOhlcBarTime);
            if (!DrawZigZagElliotLiveAlertTooltip::apply(
                    objectName, fromElliotAll, this.expertAdvisorMtf3In3.getJudgmentElliotAll(),
                    fromResult, this.expertAdvisorMtf3In3.getCorrectionTimeFrame())) {
                this.logger.error(fromMethod, "normal alert tooltip update failed");
            }
        }
    }

    /**
     * DBの保存可否にかかわらず、有効な検証CSVへ判定結果を出力する。
     */
    void writeAlertCsv(ElliotAll *fromElliotAll, Mtf3In3AlertResult &fromResult, const string fromMethod) {
        if (!Mtf3In3AlertCsvWriter::write(fromElliotAll, fromResult, "ZIGZAG_ELLIOT")) {
            this.logger.error(fromMethod, "MTF_3in3 alert validation CSV write failed");
        }
    }

    /**
     * 初めて判定する起点・方向のアラート済み状態をDBから復元する。
     *
     * テスターとDB保存無効時は従来どおり。照合失敗時はキャッシュせず、
     * 次回のバー判定で再試行する。復元は分析・描画・メール処理より前に行う。
     * @param fromReferenceTime 補正前のシグナル基準時刻。
     * @param fromIsBuy 補正前の分析方向。
     * @return 判定を継続できる場合true。
     */
    bool restoreAlertSignalCount(const datetime fromReferenceTime, const bool fromIsBuy) {
        if (!this.config.mtf3In3AlertDatabaseEnabled
                || Util::isStrategyTester() || MQLInfoInteger(MQL_OPTIMIZATION)
                || (this.marketContext.timeFrame != PERIOD_M5
                    && this.marketContext.timeFrame != PERIOD_H1)) {
            return true;
        }

        if (fromReferenceTime <= 0 || this.signalCount == NULL) {
            return false;
        }

        if (this.signalRestorer.isRestored(fromReferenceTime, fromIsBuy)) {
            return true;
        }

        if (!this.databaseReady && !this.initializeDatabase()) {
            this.logger.error(__FUNCTION__, "signal history unavailable; alert judgment deferred");
            return false;
        }

        ZigZagElliotAlertPersistenceService *persistenceService =
            this.databaseContext.getPersistenceService();

        return this.signalRestorer.restore(this.marketContext, this.databaseRun, persistenceService,
            this.signalCount, fromReferenceTime, fromIsBuy, this.logger);
    }

    /**
     * ZigZagElliotデータベースを開き、実行情報を保存する。
     *
     * 初期化に失敗した場合は、
     * データベースだけを無効化する。
     *
     * @return 保存可能になった場合true
     */
    bool initializeDatabase() {
        if (!this.config.mtf3In3AlertDatabaseEnabled) {
            return false;
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            this.logger.info(
                __FUNCTION__,
                "ZigZagElliot database is disabled during optimization."
            );

            return false;
        }

        this.databaseContext = new ZigZagElliotAlertDatabaseContext(
            this.config.mtf3In3AlertDatabaseFileName,
            this.config.mtf3In3AlertDatabaseUseCommonFolder,
            false,
            true
        );

        if (this.databaseContext == NULL || !this.databaseContext.open()) {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot database initialization failed"
            );
            this.releaseDatabase();

            return false;
        }

        this.setDatabaseRun();
        ZigZagElliotAlertPersistenceService *persistenceService =
            this.databaseContext.getPersistenceService();

        if (persistenceService == NULL
                || !persistenceService.saveRun(this.databaseRun)) {
            this.logger.error(
                __FUNCTION__,
                "ZigZagElliot database run save failed"
            );
            this.releaseDatabase();

            return false;
        }

        this.databaseReady = true;
        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "ZigZagElliot database is ready. runId=%I64d runUid=%s",
                this.databaseRun.id,
                this.databaseRun.runUid
            )
        );
        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "ZigZagElliot database save policy. testerSaveStartTime=%s effectiveSaveStartTime=%s basis=SERVER_BAR_OPEN zero=UNRESTRICTED",
                Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                    this.config.mtf3In3AlertTesterSaveStartTime
                ),
                Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                    this.snapshotWriter.getEffectiveDatabaseSaveStartTime()
                )
            )
        );

        return true;
    }

    /**
     * 現在の実行情報をデータベースEntityへ設定する。
     */
    void setDatabaseRun() {
        Mtf3In3AlertRunBuilder::build(this.config, this.marketContext.timeFrame,
            this.snapshotWriter.getEffectiveDatabaseSaveStartTime(), this.databaseRun);
    }

    /**
     * ZigZagElliotデータベース関連リソースを解放する。
     */
    void releaseDatabase() {
        this.databaseReady = false;
        this.snapshotWriter.reset();
        ZeroMemory(this.databaseRun);

        if (this.databaseContext != NULL) {
            this.databaseContext.close();
            delete this.databaseContext;
            this.databaseContext = NULL;
        }
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH
