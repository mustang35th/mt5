//+------------------------------------------------------------------+
//|                          ZigZagElliotCorrectionRecorder.mqh       |
//+------------------------------------------------------------------+
#ifndef MSTNG_CORRECTION_RECORDER_MQH
#define MSTNG_CORRECTION_RECORDER_MQH

#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * M5テスターの既存判定を補正検証DBへ記録する。
 * アラート成立・ENTRY成立に依存せず、追加分析・回数加算・通知は行わない。
 */
class ZigZagElliotCorrectionRecorder {
public:
    /**
     * 既定で記録を無効にする。
     */
    ZigZagElliotCorrectionRecorder() {
        this.enabled = false;
        this.savedCount = 0;
        this.failedCount = 0;
        this.lastSavedBar = 0;
        this.saveStart = 0;
    }

    /**
     * 記録先を閉じる。
     */
    ~ZigZagElliotCorrectionRecorder() { this.close(); }

    /**
     * 明示的に有効化したM5単体テストだけで専用Runを準備する。
     */
    void initialize(const ZigZagElliotConfig &fromConfig, MarketContext &fromMarket) {
        this.close();
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(fromMarket);
        if (!fromConfig.correctionHistoryEnabled) {
            return;
        }

        if (!Util::isStrategyTester() || MQLInfoInteger(MQL_OPTIMIZATION)
                || fromMarket.timeFrame != PERIOD_M5) {
            this.logger.info(__FUNCTION__, "Correction history disabled: M5 single tester run only");
            return;
        }

        this.saveStart = fromConfig.mtf3In3AlertTesterSaveStartTime;
        ZigZagElliotAlertRunEntity run;
        Mtf3In3AlertRunBuilder::build(fromConfig, fromMarket.timeFrame, this.saveStart, run);
        run.inputText += "|correctionHistory=V1|capture=EXISTING_M5_JUDGMENT|panels=APPLIED_ONLY";
        if (fromConfig.correctionHistoryDatabaseFileName == ""
                || !this.database.openWriter(fromConfig.correctionHistoryDatabaseFileName,
                    fromConfig.mtf3In3AlertDatabaseUseCommonFolder, fromMarket.symbolName, run)) {
            this.logger.error(__FUNCTION__, "Correction history initialization failed; no verification records will be saved");
            return;
        }

        this.enabled = true;
        this.logger.info(__FUNCTION__, StringFormat("Correction history ready. file=%s runId=%I64d saveStart=%s",
            fromConfig.correctionHistoryDatabaseFileName, this.database.getRunId(),
            TimeToString(this.saveStart, TIME_DATE | TIME_SECONDS)));
    }

    /**
     * 通常判定を終えた直後に取得済みデータを保存する。分析参照は保持しない。
     */
    void capture(ElliotAll *fromOriginal, ExpertAdvisorMTF_3in3 *fromStrategy,
            const ElliotPanelComparisonData &fromComparison) {
        if (!this.enabled || fromOriginal == NULL || fromStrategy == NULL
                || !fromOriginal.isAnalysisSucceeded || fromOriginal.elliotCurrent == NULL
                || fromOriginal.marketContext.timeFrame != PERIOD_M5) {
            return;
        }

        datetime barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        if (barTime <= 0 || barTime < this.saveStart || barTime == this.lastSavedBar) {
            return;
        }

        ZigZagElliotCorrectionRecord record;
        ZeroMemory(record);
        record.barTime = barTime;
        record.analysisTime = fromOriginal.tradeTimeInfo.serverTime;
        record.symbolName = fromOriginal.marketContext.symbolName;
        record.originalDirection = -1;
        record.correctedDirection = -1;
        record.correctionTimeFrame = (int)fromStrategy.getCorrectionTimeFrame();
        record.reason = fromComparison.reason;
        ElliotAll *selected = fromStrategy.getJudgmentElliotAll();
        string rejectReason = fromStrategy.getJudgmentAnalysisRejectReason();
        bool hasPair = fromComparison.available && selected != NULL && selected != fromOriginal
            && record.correctionTimeFrame != PERIOD_CURRENT
            && fromComparison.symbolName == record.symbolName
            && fromComparison.timeFrame == PERIOD_M5 && fromComparison.barTime == barTime;
        record.state = classify(hasPair, selected == fromOriginal,
            fromStrategy.isJudgmentPreparationPending(), rejectReason, selected != NULL);
        if (record.state == "ANALYSIS_FAILED") {
            record.reason = "補正後の波動分析に失敗しました。";
        } else if (record.state == "INPUT_INVALID") {
            record.reason = "補正判定に必要な元分析の方向・時間足情報が不正または不足しています。";
        } else if (record.state == "NOT_APPLICABLE") {
            record.reason = "逆方向の上位足が複数あるため、片足補正の対象外です。";
        }
        if (rejectReason != "") {
            record.reason += " / " + rejectReason;
        }

        Mtf3In3AlertResult result = fromStrategy.getAlertResult();
        record.isJudge = result.isJudge;
        record.isAlert = result.isAlert;
        record.isEntryEvaluated = result.isEntryEvaluated;
        record.isEntry = result.isEntry;
        record.entryResult = result.entryResult;
        if (record.state == "APPLIED") {
            record.original = fromComparison.original;
            record.corrected = fromComparison.corrected;
            Elliot *originalFrame = fromOriginal.getElliot((ENUM_TIMEFRAMES)record.correctionTimeFrame);
            Elliot *correctedFrame = selected.getElliot((ENUM_TIMEFRAMES)record.correctionTimeFrame);
            if (originalFrame != NULL && correctedFrame != NULL) {
                record.originalDirection = (int)originalFrame.isBuy;
                record.correctedDirection = (int)correctedFrame.isBuy;
            }
        }

        if (!this.database.save(record)) {
            this.failedCount++;
            this.logger.error(__FUNCTION__, StringFormat("Correction history save failed. runId=%I64d bar=%s error=%d",
                this.database.getRunId(), TimeToString(barTime, TIME_DATE | TIME_SECONDS), GetLastError()));
            return;
        }

        this.lastSavedBar = barTime;
        this.savedCount++;
        if (this.savedCount == 1 || this.savedCount % 500 == 0) {
            this.logger.info(__FUNCTION__, StringFormat("Correction history progress. runId=%I64d saved=%d failed=%d lastBar=%s",
                this.database.getRunId(), this.savedCount, this.failedCount, TimeToString(barTime, TIME_DATE | TIME_SECONDS)));
        }
    }

    /**
     * 表示用比較の有無と戦略の診断から、保存状態を区別する。
     */
    static string classify(const bool fromHasPair, const bool fromOriginalSelected,
            const bool fromPending, const string fromRejectReason, const bool fromHasSelected) {
        if (fromHasPair) {
            return "APPLIED";
        }
        if (fromPending || fromRejectReason == "M5_CORRECTION_ANALYSIS_FAILED") {
            return "ANALYSIS_FAILED";
        }
        if (fromOriginalSelected) {
            return "NONE";
        }
        if (fromRejectReason == "M5_CORRECTION_NOT_APPLICABLE") {
            return "NOT_APPLICABLE";
        }
        if (!fromHasSelected) {
            return "INPUT_INVALID";
        }

        return "SNAPSHOT_UNAVAILABLE";
    }

    /**
     * 成功・失敗件数を記録して接続を解放する。
     */
    void close() {
        if (this.enabled) {
            this.logger.info(__FUNCTION__, StringFormat("Correction history closed. runId=%I64d saved=%d failed=%d",
                this.database.getRunId(), this.savedCount, this.failedCount));
        }
        this.database.close();
        this.enabled = false;
        this.savedCount = 0;
        this.failedCount = 0;
        this.lastSavedBar = 0;
    }

private:
    /** 専用DB接続。 */
    ZigZagElliotCorrectionDatabase database;

    /** 記録可能な場合true。 */
    bool enabled;

    /** 保存開始時刻。 */
    datetime saveStart;

    /** 最後に保存した判定対象足。 */
    datetime lastSavedBar;

    /** 保存成功件数。 */
    int savedCount;

    /** 保存失敗件数。 */
    int failedCount;

    /** 検証用ログ。 */
    Logger logger;
};

#endif // MSTNG_CORRECTION_RECORDER_MQH
