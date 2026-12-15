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
#include <Mstng\Draw\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\ElliotAlertObjectName.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3AlertCsvWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ElliotEntryBackground.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertDisplay.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertSignalRestorer.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotCorrectionRecorder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotLiveComparisonBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotStrategyFactory.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Signal\SignalCount.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\Util.mqh>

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
        this.alertCsvEnabled = false;
        this.correctionPending = false;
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
     * @param fromConfig 通常版で時間足別の条件を確定済みの設定。判定とRun記録で共用する。
     * @return 初期化に成功した場合true
     */
    bool initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig
    ) {
        this.destroy();

        this.marketContext = fromMarketContext;
        this.config = fromConfig;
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

        this.expertAdvisorMtf3In3 = ZigZagElliotStrategyFactory::create(this.marketContext, this.config);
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
        this.databaseSession.initialize(this.marketContext, this.config.mtf3In3AlertTesterSaveStartTime);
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
        if (!ElliotCorrectionValidator::matchesBar(fromCurrent, this.panelComparison)) {
            return;
        }

        fromData = this.panelComparison;
    }

    /**
     * 通常分析失敗時に古い比較値を失効させる。
     */
    void clearPanelComparison() { this.panelComparison.clear(); }

    /**
     * 今回の判定で補正対象が決まった後に再分析の準備ができなかった場合だけtrue。
     */
    bool isJudgmentPreparationPending() const {
        return this.correctionPending;
    }

    /**
     * MTF_3in3アラートを分析し、必要に応じて検証CSVを出力する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromShowEntryBackground M1・M5の背景を表示する場合true。
     * @return 同じ判定で決まったM1・M5の背景表示状態。
     */
    ElliotEntryBackgroundResult execute(ElliotAll *fromElliotAll, const bool fromShowEntryBackground = false) {
        this.correctionPending = false;
        this.panelComparison.clear();
        ElliotEntryBackgroundResult background = {};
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
        ZigZagElliotJudgmentResult judgment;
        judgment.capture(this.expertAdvisorMtf3In3);
        this.correctionPending = judgment.pending;

        this.captureCorrection(fromElliotAll, judgment);

        bool isDatabaseSaveAllowed = this.databaseSession.isSaveAllowed(fromElliotAll,
            this.config.mtf3In3AlertDatabaseEnabled);

        if (!judgment.result.isAlert) {
            if (fromShowEntryBackground) {
                background.applyPreparation(this.expertAdvisorMtf3In3.getBackgroundPreparationDirection());
            }

            return background;
        }

        if (isDatabaseSaveAllowed) {
            judgment.captureAlertText(this.expertAdvisorMtf3In3);
        }

        this.processAlert(fromElliotAll, judgment, fromShowEntryBackground, isDatabaseSaveAllowed, background, __FUNCTION__);

        return background;
    }

    /**
     * シグナル回数とMTF_3in3固定描画オブジェクトを解放する。
     */
    void destroy() {
        this.correctionPending = false;
        this.correctionRecorder.close();
        this.panelComparison.clear();
        this.panelConversion.clear();
        this.testerProgress = NULL;
        this.databaseSession.releaseDatabase();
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
            Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_TEXT,
            0,
            -1
        );
    }

private:
    /** 早期終了時に前回の補正待ちを再利用しないため、実行ごとに初期化する。 */
    bool correctionPending;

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

    /** 通常版アラートの接続・Run・保存期間。 */
    Mtf3In3AlertDatabaseSession databaseSession;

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
     * アラート未成立でも、再分析せずに同じ判定時点の比較データと補正記録を残す。
     */
    void captureCorrection(ElliotAll *fromElliotAll, const ZigZagElliotJudgmentResult &fromJudgment) {
        ZigZagElliotLiveComparisonBuilder::build(fromElliotAll, fromJudgment,
            this.config, this.panelConversion, this.panelComparison);
        this.correctionRecorder.capture(fromElliotAll, fromJudgment, this.panelComparison);
    }

    /**
     * 成立したアラートの同じ判定結果を背景・描画・DB・CSVに順番に渡す。
     * DB保存期間外も描画とCSV出力は行い、ログには呼出元のメソッド名を残す。
     */
    void processAlert(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment,
            const bool fromShowEntryBackground,
            const bool fromDatabaseSaveAllowed, ElliotEntryBackgroundResult &fromBackground, const string fromMethod) {
        if (fromShowEntryBackground) {
            fromBackground.applyAlert(fromJudgment.result);
        }

        Mtf3In3AlertDisplay::draw(this.marketContext, this.config.entryVerticalLineEnabled,
            fromElliotAll, fromJudgment, this.logger, fromMethod);

        if (fromDatabaseSaveAllowed) {
            this.databaseSession.save(fromElliotAll, fromJudgment, this.testerProgress);
        }

        if (this.alertCsvEnabled) {
            this.writeAlertCsv(fromElliotAll, fromJudgment.result, fromMethod);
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

        // 接続済みならrestore内で一度だけ確認する。未接続時は不要な再接続を避ける。
        if (!this.databaseSession.isReady()) {
            ENUM_ALERT_RESTORE_ACTION action =
                this.signalRestorer.getRestoreAction(this.signalCount, fromReferenceTime, fromIsBuy);
            if (action != ALERT_RESTORE_LOOKUP) {
                return action == ALERT_RESTORE_CHECKED;
            }

            if (!this.initializeDatabase()) {
                this.logger.error(__FUNCTION__, "signal history unavailable; alert judgment deferred");
                return false;
            }
        }

        return this.databaseSession.restore(this.signalRestorer, this.marketContext, this.signalCount,
            fromReferenceTime, fromIsBuy, this.logger);
    }

    /**
     * 初回とアラート回数復元時の再試行に同じ起動設定を使う。
     */
    bool initializeDatabase() {
        return this.databaseSession.open(this.config, this.marketContext.timeFrame, this.logger, __FUNCTION__);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH
