//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertDisplay.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertOutput.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSignalRestorer.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotStrategyFactory.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotAlertExecutionResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotDecisionLog.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ZigZagElliotAnalysisCheck.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotEntryBackground.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ElliotCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ZigZagElliotCorrectionRecorder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ZigZagElliotLiveComparisonState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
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
        this.databaseSession = GetPointer(this.fixedSession);
        this.testerProgress = NULL;
        this.expertAdvisorMtf3In3 = NULL;
        this.signalCount = NULL;
        ZeroMemory(this.lastExecution);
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
        this.lastDecisionBar = 0;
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
        this.baseFile = this.config.mtf3In3AlertDatabaseFileName;
        if (this.config.alertFirstYear == 0) {
            this.initializeDatabase();
        }

        this.correctionRecorder.initialize(this.config, this.marketContext);

        return true;
    }

    /**
     * 呼び出し元が所有するテスター進捗へ保存成功を通知する。
     */
    void setTesterProgress(ZigZagElliotTesterProgress *fromProgress) { this.testerProgress = fromProgress; }

    /**
     * 通常タイマーから、判定・表示・通知を繰り返さずに保存だけを再試行する。
     */
    void retryPendingSnapshotIfDue() {
        this.databaseSession.retryPendingSnapshotIfDue(this.testerProgress);
        for (int i = this.yearSessions.Total() - 1; i >= 0; i--) {
            Mtf3In3AlertDatabaseSession *session = this.yearSessions.At(i);
            if (session == this.databaseSession) {
                continue;
            }

            session.retryPendingSnapshotIfDue(this.testerProgress);
            if (!session.hasPending()) {
                this.yearSessions.Delete(i);
            }
        }
    }

    /**
     * 同じ分析更新で取得した表示用レートを渡す。H1値幅注意OFFでもJPY列を保持する。
     */
    void setPanelJpyConversion(const JpyPipConversion &fromConversion) { this.comparisonState.setConversion(fromConversion); }

    /**
     * パネルと同じ判定で採用された補正波動を借用する。次の判定前に参照を解除する。
     */
    ElliotAll *getChartCorrection(ElliotAll *fromOriginal, string &toLabel) {
        if (this.expertAdvisorMtf3In3 == NULL || !this.comparisonState.panelComparison.available
                || !ElliotCorrectionValidator::matchesBar(fromOriginal, this.comparisonState.panelComparison)) {
            return NULL;
        }

        ElliotAll *selected = this.expertAdvisorMtf3In3.getJudgmentElliotAll();
        if (selected == fromOriginal || !ElliotCorrectionValidator::matchesEvaluation(
                fromOriginal, selected, this.comparisonState.panelComparison)) {
            this.clearPanelComparison();

            return NULL;
        }

        ENUM_TIMEFRAMES first = (ENUM_TIMEFRAMES)this.comparisonState.panelComparison.correctionTimeFrame;
        Elliot *frame = selected.getElliot(first);
        if (frame == NULL) {
            this.clearPanelComparison();

            return NULL;
        }

        toLabel = this.comparisonState.panelComparison.chartLabel;

        return selected;
    }

    /**
     * 同じ銘柄・時間足・対象足の比較値だけを現在パネルへコピーする。
     * 足内の最新分析とは時刻が異なり得るため、元・補正後の組を丸ごと返す。
     */
    void copyPanelComparison(ElliotAll *fromCurrent, ElliotPanelComparisonData &fromData) {
        this.comparisonState.copyPanelComparison(fromCurrent, fromData);
    }

    /**
     * 通常分析失敗時に古い比較値を失効させる。
     */
    void clearPanelComparison() { this.comparisonState.clear(); }

    /**
     * 今回の判定で補正対象が決まった後に再分析の準備ができなかった場合だけtrue。
     */
    bool isJudgmentPreparationPending() const {
        return this.lastExecution.correctionPending;
    }

    /**
     * MTF_3in3アラートを分析し、必要に応じて検証CSVを出力する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromShowEntryBackground M1・M5の背景を表示する場合true。
     * @return 同じ判定で決まったM1・M5の背景表示状態。
     */
    ElliotEntryBackgroundResult execute(ElliotAll *fromElliotAll, const bool fromShowEntryBackground = false) {
        ZigZagElliotAlertExecutionResult execution = this.executeWithResult(fromElliotAll, fromShowEntryBackground);

        return execution.background;
    }

    /**
     * 背景と補正待ちを同じ判定から返す。早期終了時はどちらも未成立とする。
     */
    ZigZagElliotAlertExecutionResult executeWithResult(ElliotAll *fromElliotAll, const bool fromShowEntryBackground) {
        ZeroMemory(this.lastExecution);
        this.comparisonState.clear();
        if (this.config.alertFirstYear > 0 && this.config.mtf3In3AlertDatabaseEnabled
                && this.canAnalyze(fromElliotAll)
                && !this.selectYear(fromElliotAll.elliotCurrent.currentOhlcBarTime)) {
            this.lastExecution.signalRestorePending = true;

            return this.lastExecution;
        }

        ZigZagElliotJudgmentResult judgment;
        if (!this.prepareSignal(fromElliotAll, judgment)) {
            return this.lastExecution;
        }

        this.evaluateSignal(fromElliotAll, judgment);
        this.captureCorrection(fromElliotAll, judgment);

        this.databaseSession.retryLiveOpenIfDue(this.config, this.marketContext.timeFrame, this.logger, __FUNCTION__);
        bool isDatabaseSaveAllowed = this.databaseSession.isSaveAllowed(fromElliotAll,
            this.config.mtf3In3AlertDatabaseEnabled);

        if (fromShowEntryBackground) {
            this.applyEntryBackground(judgment);
        }

        if (!judgment.result.isAlert) {
            return this.lastExecution;
        }

        if (isDatabaseSaveAllowed) {
            judgment.captureAlertText(this.expertAdvisorMtf3In3);
        }

        Mtf3In3AlertOutput::processAlert(this.marketContext, this.config, fromElliotAll, judgment,
            isDatabaseSaveAllowed, this.databaseSession, this.testerProgress, this.logger, __FUNCTION__);

        return this.lastExecution;
    }

    /**
     * シグナル回数とMTF_3in3固定描画オブジェクトを解放する。
     */
    void destroy() {
        ZeroMemory(this.lastExecution);
        this.correctionRecorder.close();
        this.comparisonState.reset();
        this.testerProgress = NULL;
        this.databaseSession = GetPointer(this.fixedSession);
        this.databaseSession.releaseDatabase();
        this.yearSessions.Clear();
        this.signalRestorer.reset();
        Mtf3In3AlertDisplay::clearEntryLines();

        if (this.expertAdvisorMtf3In3 != NULL) {
            delete this.expertAdvisorMtf3In3;
            this.expertAdvisorMtf3In3 = NULL;
        }

        if (this.signalCount != NULL) {
            delete this.signalCount;
            this.signalCount = NULL;
        }

        Mtf3In3AlertDisplay::clearSignals();
    }

private:
    /** 早期終了時に前回の補正待ちを再利用しないため、実行ごとに初期化する。 */
    ZigZagElliotAlertExecutionResult lastExecution;

    /** 端末間照合用に判定を記録した直近のM1足。 */
    datetime lastDecisionBar;

    /** M5テスター専用の補正検証記録。 */
    ZigZagElliotCorrectionRecorder correctionRecorder;

    /** 判定時点の補正比較と表示用換算。 */
    ZigZagElliotLiveComparisonState comparisonState;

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

    /** ZigZagElliot設定。 */
    ZigZagElliotConfig config;

    /** 通常版アラートの接続・Run・保存期間。 */
    Mtf3In3AlertDatabaseSession *databaseSession;

    /** テスターと固定DB用の接続。 */
    Mtf3In3AlertDatabaseSession fixedSession;

    /** 保存待ちのある過年度と現年度の接続を所有する。 */
    CArrayObj yearSessions;

    /** 年を付ける前の入力ファイル名。 */
    string baseFile;

    /**
     * 判定前に対象足の保存先を確定し、Runと保存待ちを年ごとに隔離する。
     */
    bool selectYear(const datetime fromBar) {
        int year = DatabaseYear::resolve(fromBar, this.config.alertFirstYear);
        if (year < 0) {
            return false;
        }

        if (this.databaseSession.year == year) {
            return true;
        }

        Mtf3In3AlertDatabaseSession *selected = NULL;
        for (int i = 0; i < this.yearSessions.Total(); i++) {
            Mtf3In3AlertDatabaseSession *candidate = this.yearSessions.At(i);
            if (candidate.year == year) {
                selected = candidate;
                break;
            }
        }

        if (selected == NULL) {
            selected = new Mtf3In3AlertDatabaseSession();
            if (selected == NULL) {
                return false;
            }

            if (!this.yearSessions.Add(selected)) {
                delete selected;

                return false;
            }

            selected.year = year;
            selected.initialize(this.marketContext, this.config.mtf3In3AlertTesterSaveStartTime);
        }

        this.databaseSession = selected;
        this.config.mtf3In3AlertDatabaseFileName = DatabaseYear::path(this.baseFile, year);
        this.signalRestorer.configureYear(this.baseFile, this.config.mtf3In3AlertDatabaseUseCommonFolder,
            this.config.alertFirstYear, year);
        DatabaseYear::prepareFolder(year, this.config.mtf3In3AlertDatabaseUseCommonFolder, this.baseFile);
        this.logger.info(__FUNCTION__, "ALERT_DB_YEAR file=" + this.config.mtf3In3AlertDatabaseFileName);
        this.initializeDatabase();

        return true;
    }

    /**
     * 判定に必要な分析結果を確認し、補正前の起点・方向で通知回数を復元する。
     */
    bool prepareSignal(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment) {
        if (!this.canAnalyze(fromElliotAll) || !fromJudgment.captureSource(fromElliotAll)) {
            return false;
        }

        if (!this.restoreAlertSignalCount(fromJudgment.signalTime, fromJudgment.signalIsBuy)) {
            this.lastExecution.signalRestorePending = true;

            return false;
        }

        // 再接続・照合中に新足へ進んだ場合は、通知回数を加算する前に中止する。
        if (Mtf3In3AlertDatabaseSession::supportsSignalRestore(this.config, this.marketContext.timeFrame)
                && iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0)
                    != fromElliotAll.elliotCurrent.currentOhlcBarTime) {
            this.lastExecution.barChanged = true;

            return false;
        }

        return true;
    }

    /**
     * H1値幅注意を準備し、1回の判定から通知・補正待ちの状態を取得する。
     */
    void evaluateSignal(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment) {
        this.prepareH1RangeWarning(fromElliotAll);
        // 通常版のCSVは専用Writerが作成する。戦略内部の詳細文字列は使わない。
        this.expertAdvisorMtf3In3.analyze(fromElliotAll, this.signalCount, ZZE_ENTRY_SIGNAL_COUNT, EA_CSV_DISABLED);

        fromJudgment.capture(this.expertAdvisorMtf3In3);
        if (this.config.decisionLogEnabled) {
            ZigZagElliotDecisionLog::write("Indicator", fromElliotAll, fromJudgment,
                fromJudgment.result.signalCount, fromJudgment.result.isEntry);
        }

        this.lastExecution.correctionPending = fromJudgment.pending;
        this.recordM1Decision(fromElliotAll.elliotCurrent.currentOhlcBarTime, fromJudgment);
    }

    /**
     * 同じ足の不成立理由も端末間で照合できるよう、補正待ちを除く最初の判定を記録する。
     */
    void recordM1Decision(const datetime fromBar, const ZigZagElliotJudgmentResult &fromJudgment) {
        if (this.marketContext.timeFrame != PERIOD_M1 || fromBar <= 0 || fromBar == this.lastDecisionBar
                || fromJudgment.pending || Util::isStrategyTester()) {
            return;
        }

        this.lastDecisionBar = fromBar;
        this.logger.info(__FUNCTION__, StringFormat(
            "M1_DECISION barSrv=%I64d nowSrv=%I64d buy=%d step=%s correction=%s reject=%s signal=%d entryCount=%d alert=%d entry=%d result=%s",
            (long)fromBar, (long)TimeCurrent(), (int)fromJudgment.result.isBuy,
            EnumToString(fromJudgment.step), EnumToString(fromJudgment.correctionTimeFrame),
            fromJudgment.rejectReason, fromJudgment.result.signalCount, fromJudgment.result.entryCount,
            (int)fromJudgment.result.isAlert, (int)fromJudgment.result.isEntry, fromJudgment.result.entryResult));
    }

    /**
     * 成立時はアラートの背景を、未成立時は準備中の方向を反映する。
     */
    void applyEntryBackground(ZigZagElliotJudgmentResult &fromJudgment) {
        if (fromJudgment.result.isAlert) {
            this.lastExecution.background.applyAlert(fromJudgment.result);
        } else {
            fromJudgment.capturePreparation(this.expertAdvisorMtf3In3);
            this.lastExecution.background.applyPreparation(fromJudgment.preparationDirection);
        }
    }

    /**
     * シグナル回数を復元する前に、依存オブジェクトと分析結果を確認する。
     */
    bool canAnalyze(ElliotAll *fromElliotAll) {
        if (this.expertAdvisorMtf3In3 == NULL || this.signalCount == NULL) {
            return false;
        }

        return this.marketContext.timeFrame <= PERIOD_H1
            && ZigZagElliotAnalysisCheck::hasCurrent(fromElliotAll);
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
        this.comparisonState.build(fromElliotAll, fromJudgment, this.config);
        this.correctionRecorder.capture(fromElliotAll, fromJudgment, this.comparisonState.panelComparison);
    }

    /**
     * 初めて判定する起点・方向のアラート済み状態をDBから復元する。
     *
     * テスターとDB保存無効時は従来どおり。照合失敗時はキャッシュせず、
     * 同じ足の次回分析で再試行する。復元は分析・描画・メール処理より前に行う。
     * @param fromReferenceTime 補正前のシグナル基準時刻。
     * @param fromIsBuy 補正前の分析方向。
     * @return 判定を継続できる場合true。
     */
    bool restoreAlertSignalCount(const datetime fromReferenceTime, const bool fromIsBuy) {
        return this.databaseSession.restoreIfRequired(this.config, this.marketContext, this.signalRestorer,
            this.signalCount, fromReferenceTime, fromIsBuy, this.logger, __FUNCTION__);
    }

    /**
     * 起動時の設定で初回のアラートDB接続を開く。
     */
    bool initializeDatabase() {
        return this.databaseSession.open(this.config, this.marketContext.timeFrame, this.logger, __FUNCTION__);
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_MTF3_IN3_ALERT_CONTROLLER_MQH
