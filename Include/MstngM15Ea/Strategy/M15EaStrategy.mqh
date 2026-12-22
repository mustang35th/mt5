//+------------------------------------------------------------------+
//|                                                M15EaStrategy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_STRATEGY_MQH
#define MSTNGM15EA_STRATEGY_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Strategy\EaAnalysisPreparation.mqh>
#include <MstngM15Ea\Config\M15EaConfig.mqh>
#include <MstngM15Ea\Strategy\M15EaStrategyDecision.mqh>

/**
 * MN1→W1→D1→H4→H1→M15の分析リソースを所有するM15専用アダプター。
 * Entryの実行周期・バー消費はControllerが管理し、トレイル分析と分離する。
 */
class M15EaStrategy : public EaAnalysisPreparation {
public:
    /**
     * 所有リソースを空状態で初期化する。
     */
    M15EaStrategy() {
        this.elliotAll = NULL;
        this.directionCorrectionEnabled = true;
        this.h4MaxFibonacciExpansionPercent = 161.8;
        this.h1MaxFibonacciExpansionPercent = 161.8;
    }

    /**
     * 分析とハンドルを解放する。
     */
    ~M15EaStrategy() {
        this.destroy();
    }

    /**
     * M15固定で既存Profileのハンドル構成と判定設定を準備する。
     *
     * @param fromSymbol 対象シンボル。
     * @return 初期化に成功した場合true。
     */
    bool initialize(const string fromSymbol, const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        this.destroy();

        if (!M15EaConfig::isFibonacciExpansionLimitValid(fromH4MaxFibonacciExpansionPercent)
                || !M15EaConfig::isFibonacciExpansionLimitValid(fromH1MaxFibonacciExpansionPercent)) {
            this.lastError = "INVALID_HIGHER_FE_LIMIT";

            return false;
        }

        this.directionCorrectionEnabled = fromDirectionCorrectionEnabled;
        this.h4MaxFibonacciExpansionPercent = fromH4MaxFibonacciExpansionPercent;
        this.h1MaxFibonacciExpansionPercent = fromH1MaxFibonacciExpansionPercent;
        if (!this.initializeHistory(fromSymbol, PERIOD_M15)) {
            this.lastError = "ANALYSIS_HISTORY_CONFIGURATION_INVALID";

            return false;
        }

        return this.initializeHandles();
    }

    /**
     * shift 0を変更せず分析し、Judge前のキーを取り出す。
     *
     * @param fromSnapshot 分析結果の格納先。
     * @return 分析成功の場合true。失敗は回数を消費しない。
     */
    bool analyze(M15EaStrategySnapshot &fromSnapshot) {
        fromSnapshot.reset();
        this.isPrepared = false;

        if (this.elliotAll != NULL) {
            delete this.elliotAll;
            this.elliotAll = NULL;
        }

        if (!this.prepareHistory()) {
            return false;
        }

        datetime barTime = iTime(this.marketContext.symbolName, PERIOD_M15, 0);
        this.elliotAll = new ElliotAll(this.marketContext);

        if (this.elliotAll == NULL) {
            this.lastError = "ANALYSIS_UNAVAILABLE";

            return false;
        }

        this.elliotAll.isTimer = !Util::isStrategyTester();
        this.elliotAll.setAnalysisStartTimeFrame(
            Mtf3In3H1Policy::getAnalysisStartTimeFrame()
        );
        this.elliotAll.isMailValidationFileEnabled = false;
        this.elliotAll.isH1DisplayWaveEntryLimitEnabled = false;
        this.elliotAll.isCurrencyStrengthEntryFilterEnabled = false;
        this.elliotAll.isSendMail = false;
        this.elliotAll.timerSeconds = 30;
        this.elliotAll.setOscillatorHandlePool(this.handlePool);

        LoggerRepeatScope logScope;
        Logger::beginTesterRepeatScope(this.marketContext.symbolName, barTime, logScope);
        this.elliotAll.analyze();
        Logger::endTesterRepeatScope(logScope, this.elliotAll.isAnalysisSucceeded);

        if (barTime != iTime(this.marketContext.symbolName, PERIOD_M15, 0)) {
            this.lastError = "ANALYSIS_BAR_CHANGED";

            return false;
        }

        M15EaStrategyDecision decision;
        this.isPrepared = decision.prepare(this.elliotAll, barTime, fromSnapshot);
        this.lastError = "";

        if (!this.isPrepared) {
            this.lastError = fromSnapshot.reasonCode;
        }

        return this.isPrepared;
    }

    /**
     * 直前の分析に保存済み回数を適用し、既存戦略を1回だけ実行する。
     *
     * @param fromPreviousCount このキーの保存済み回数。
     * @param fromSnapshot analyzeが返したスナップショット。
     * @return Judgeを評価できた場合true。
     */
    bool evaluate(const int fromPreviousCount, M15EaStrategySnapshot &fromSnapshot) {
        if (!this.isPrepared) {
            this.lastError = "ANALYSIS_NOT_PREPARED";

            return false;
        }

        this.isPrepared = false;
        M15EaStrategyDecision decision;
        bool isSucceeded = decision.evaluate(
            this.elliotAll, fromPreviousCount, fromSnapshot,
            this.directionCorrectionEnabled, this.h4MaxFibonacciExpansionPercent,
            this.h1MaxFibonacciExpansionPercent
        );

        this.lastError = "";

        if (!isSucceeded) {
            this.lastError = fromSnapshot.reasonCode;
        }

        return isSucceeded;
    }

    /**
     * 最新M15 Waveを返す。次の分析まで有効な非所有参照。
     */
    Wave *getWave() {
        if (this.elliotAll == NULL || !this.elliotAll.isAnalysisSucceeded
                || this.elliotAll.elliotCurrent == NULL) {
            return NULL;
        }

        return this.elliotAll.elliotCurrent.getLatestWave();
    }

    /**
     * 分析とハンドルを順に解放する。
     */
    void destroy() {
        this.resetHistory();

        if (this.elliotAll != NULL) {
            delete this.elliotAll;
            this.elliotAll = NULL;
        }

        this.releaseHandles();
    }

private:
    /** D1・H4・H1の片足方向補正。 */
    bool directionCorrectionEnabled;

    /** H4のFE上限。 */
    double h4MaxFibonacciExpansionPercent;

    /** H1のFE上限。 */
    double h1MaxFibonacciExpansionPercent;

    /** 所有分析結果。 */
    ElliotAll *elliotAll;
};

#endif
