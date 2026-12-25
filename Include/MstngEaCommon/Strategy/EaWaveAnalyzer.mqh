//+------------------------------------------------------------------+
//|                                               EaWaveAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EAWAVEANALYZER_MQH
#define MSTNGEACOMMON_STRATEGY_EAWAVEANALYZER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Strategy\EaAnalysisPreparation.mqh>

/**
 * EAの銘柄・基準足ごとに波動分析の結果を所有する。
 * 通貨強弱の取得や分析結果の採否は各EAのStrategyが決める。
 */
class EaWaveAnalyzer : public EaAnalysisPreparation {
public:
    /**
     * 初回分析前は波動を保持しない。
     */
    EaWaveAnalyzer() {
        this.elliotAll = NULL;
    }

    /**
     * 基準足の最新Waveを返す。次の分析まで有効な非所有参照。
     */
    Wave *getWave() {
        if (this.elliotAll == NULL || !this.elliotAll.isAnalysisSucceeded
                || this.elliotAll.elliotCurrent == NULL) {
            return NULL;
        }

        return this.elliotAll.elliotCurrent.getLatestWave();
    }

protected:
    /**
     * M15・H1の波動分析を実行し、時間足別の判定に必要な情報を準備する。
     * 履歴不足・足の変更時には判定に進まず、前回の準備完了状態も引き継がない。
     */
    template<typename Snapshot, typename Decision>
    bool analyzeSnapshot(Snapshot &fromSnapshot, Decision &fromDecision,
            const ENUM_TIMEFRAMES fromStartTimeFrame, const bool fromForEntry = true) {
        fromSnapshot.reset();
        datetime barTime = 0;
        if (!this.beginAnalysis(barTime)
                || !this.createAnalysis(fromStartTimeFrame)
                || !this.runAnalysis(barTime)) {
            return false;
        }

        bool prepared = fromDecision.prepare(this.elliotAll, barTime, fromSnapshot);

        return this.finishPreparation(prepared, fromSnapshot.reasonCode, fromForEntry);
    }

    /**
     * 前回結果を破棄し、履歴が揃った時点の基準足を記録する。
     *
     * @param fromBarTime 通貨強弱の取得と分析後の足変更確認に使う開始時刻。
     */
    bool beginAnalysis(datetime &fromBarTime) {
        this.isPrepared = false;
        this.releaseAnalysis();

        if (!this.prepareHistory()) {
            return false;
        }

        fromBarTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);

        return true;
    }

    /**
     * EA固有の事前確認が済んでから、通知を無効にして分析を準備する。
     */
    bool createAnalysis(const ENUM_TIMEFRAMES fromStartTimeFrame) {
        this.elliotAll = new ElliotAll(this.marketContext);

        if (this.elliotAll == NULL) {
            this.lastError = "ANALYSIS_UNAVAILABLE";

            return false;
        }

        this.elliotAll.isTimer = !Util::isStrategyTester();
        this.elliotAll.setAnalysisStartTimeFrame(fromStartTimeFrame);
        this.elliotAll.isMailValidationFileEnabled = false;
        this.elliotAll.isH1DisplayWaveEntryLimitEnabled = false;
        this.elliotAll.isCurrencyStrengthEntryFilterEnabled = false;
        this.elliotAll.isSendMail = false;
        this.elliotAll.timerSeconds = 30;
        this.elliotAll.setOscillatorHandlePool(this.handlePool);

        return true;
    }

    /**
     * ログの集約範囲を波動分析に限定し、分析中に足が変わったら判定を中止する。
     *
     * @return 基準足が変わらず、各EAで分析結果の確認に進める場合true。
     */
    bool runAnalysis(const datetime fromBarTime) {
        LoggerRepeatScope logScope;
        Logger::beginTesterRepeatScope(this.marketContext.symbolName, fromBarTime, logScope);
        this.elliotAll.analyze();
        Logger::endTesterRepeatScope(logScope, this.elliotAll.isAnalysisSucceeded);

        if (fromBarTime != iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0)) {
            this.lastError = "ANALYSIS_BAR_CHANGED";

            return false;
        }

        return true;
    }

    /**
     * 分析結果の利用可否を記録する。M5のトレイル専用分析は成功してもEntryに使わない。
     */
    bool finishPreparation(const bool fromSucceeded, const string fromReason, const bool fromForEntry = true) {
        this.isPrepared = fromForEntry && fromSucceeded;

        return this.finishEvaluation(fromSucceeded, fromReason);
    }

    /**
     * 準備済みの分析を一度だけ消費し、時間足別の評価結果と失敗理由を反映する。
     */
    template<typename Snapshot, typename Decision>
    bool evaluateSnapshot(const int fromPreviousCount, Snapshot &fromSnapshot, Decision &fromDecision) {
        if (!this.beginEvaluation()) {
            return false;
        }

        bool isSucceeded = fromDecision.evaluate(this.elliotAll, fromPreviousCount, fromSnapshot);

        return this.finishEvaluation(isSucceeded, fromSnapshot.reasonCode);
    }

    /**
     * 評価開始時に準備状態を消費し、失敗した場合も同じ分析の再使用を防ぐ。
     */
    bool beginEvaluation() {
        if (!this.isPrepared) {
            this.lastError = "ANALYSIS_NOT_PREPARED";

            return false;
        }

        this.isPrepared = false;

        return true;
    }

    /**
     * 成功時は前回の失敗を解除し、失敗時は判定が返した理由を保持する。
     */
    bool finishEvaluation(const bool fromSucceeded, const string fromReason) {
        this.lastError = "";
        if (!fromSucceeded) {
            this.lastError = fromReason;
        }

        return fromSucceeded;
    }

    /**
     * 分析結果が参照するハンドルを最後に解放する。
     */
    void destroyAnalysis() {
        this.resetHistory();
        this.releaseAnalysis();
        this.releaseHandles();
    }

    /** 次回の分析開始または終了処理まで所有する波動分析結果。 */
    ElliotAll *elliotAll;

private:
    /**
     * ハンドルを残して直前の分析結果だけを破棄する。
     */
    void releaseAnalysis() {
        if (this.elliotAll != NULL) {
            delete this.elliotAll;
            this.elliotAll = NULL;
        }
    }
};

#endif
