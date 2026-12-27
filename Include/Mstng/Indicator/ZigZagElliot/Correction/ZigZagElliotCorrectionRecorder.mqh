//+------------------------------------------------------------------+
//|                               ZigZagElliotCorrectionRecorder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CORRECTION_RECORDER_MQH
#define MSTNG_CORRECTION_RECORDER_MQH

#include <Mstng\Common\ElliotCorrectionReason.mqh>
#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ElliotCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5CorrectionOutcome.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5CorrectionRecordBuilder.mqh>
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
        this.resetRecordingState();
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
    void capture(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            const ElliotPanelComparisonData &fromComparison) {
        datetime barTime = this.resolveCaptureBarTime(fromOriginal);
        if (barTime == 0) {
            return;
        }

        ZigZagElliotCorrectionRecord record;
        buildRecord(fromOriginal, fromJudgment, fromComparison, record);
        this.saveRecord(record, barTime, __FUNCTION__);
    }

    /**
     * 表示用比較の有無と戦略の診断から、保存状態を区別する。
     */
    static string classify(const bool fromHasPair, const bool fromOriginalSelected,
            const bool fromPending, const string fromRejectReason, const bool fromHasSelected) {
        if (fromHasPair) {
            return ElliotCorrectionState::APPLIED;
        }
        if (fromPending || fromRejectReason == ElliotCorrectionReason::M5_CORRECTION_ANALYSIS_FAILED) {
            return ElliotCorrectionState::ANALYSIS_FAILED;
        }
        if (fromOriginalSelected) {
            return ElliotCorrectionState::NONE;
        }
        if (fromRejectReason == ElliotCorrectionReason::M5_CORRECTION_NOT_APPLICABLE
            || fromRejectReason == "CORRECTION_LIMIT_EXCEEDED"
            || fromRejectReason == "H4_EMA200_UNMATCHED_OR_UNAVAILABLE"
            || fromRejectReason == "H1_EMA200_UNMATCHED_OR_UNAVAILABLE") {
            return ElliotCorrectionState::NOT_APPLICABLE;
        }
        if (!fromHasSelected) {
            return ElliotCorrectionState::INPUT_INVALID;
        }

        return ElliotCorrectionState::SNAPSHOT_UNAVAILABLE;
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
        this.resetRecordingState();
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

    /**
     * 記録状態を初期化する。保存開始日時はRunの初期化時に設定する。
     */
    void resetRecordingState() {
        this.enabled = false;
        this.savedCount = 0;
        this.failedCount = 0;
        this.lastSavedBar = 0;
    }

    /**
     * 保存開始前・保存済み・分析未準備の足は対象外として0を返す。
     */
    datetime resolveCaptureBarTime(ElliotAll *fromOriginal) const {
        if (!this.enabled || !ElliotCorrectionValidator::isReady(fromOriginal)
                || fromOriginal.marketContext.timeFrame != PERIOD_M5) {
            return 0;
        }

        datetime barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        if (barTime <= 0 || barTime < this.saveStart || barTime == this.lastSavedBar) {
            return 0;
        }

        return barTime;
    }

    /**
     * 取得済みの判定と同じ足の比較情報から保存レコードを構築する。
     */
    static void buildRecord(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            const ElliotPanelComparisonData &fromComparison, ZigZagElliotCorrectionRecord &fromRecord) {
        M5CorrectionRecordBuilder::initialize(fromOriginal, fromRecord);
        fromRecord.correctionTimeFrame = (int)fromJudgment.correctionTimeFrame;

        ElliotAll *selected = fromJudgment.selected;
        string rejectReason = fromJudgment.rejectReason;
        bool hasPair = fromComparison.available && selected != NULL && selected != fromOriginal
            && fromRecord.correctionTimeFrame != PERIOD_CURRENT
            && ElliotCorrectionValidator::matchesBar(fromOriginal, fromComparison);
        string state = classify(hasPair, selected == fromOriginal,
            fromJudgment.pending, rejectReason, selected != NULL);
        M5CorrectionOutcome::apply(fromRecord, state, hasPair, false, fromComparison.reason, rejectReason);

        M5CorrectionRecordBuilder::applyJudgment(fromRecord, fromJudgment.result, fromComparison, fromOriginal, selected);
    }

    /**
     * 保存に失敗した足は次回も記録対象に残す。
     */
    void saveRecord(ZigZagElliotCorrectionRecord &fromRecord, const datetime fromBarTime, const string fromMethod) {
        if (!this.database.save(fromRecord)) {
            this.failedCount++;
            this.logger.error(fromMethod, StringFormat("Correction history save failed. runId=%I64d bar=%s error=%d",
                this.database.getRunId(), TimeToString(fromBarTime, TIME_DATE | TIME_SECONDS), GetLastError()));

            return;
        }

        this.recordSuccess(fromBarTime, fromMethod);
    }

    /**
     * 保存済み足を確定し、初回と500件ごとに進捗を記録する。
     */
    void recordSuccess(const datetime fromBarTime, const string fromMethod) {
        this.lastSavedBar = fromBarTime;
        this.savedCount++;
        if (this.savedCount == 1 || this.savedCount % 500 == 0) {
            this.logger.info(fromMethod, StringFormat("Correction history progress. runId=%I64d saved=%d failed=%d lastBar=%s",
                this.database.getRunId(), this.savedCount, this.failedCount, TimeToString(fromBarTime, TIME_DATE | TIME_SECONDS)));
        }
    }
};

#endif // MSTNG_CORRECTION_RECORDER_MQH
