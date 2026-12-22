//+------------------------------------------------------------------+
//|                                                 H1EaStrategy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_STRATEGY_MQH
#define MSTNGH1EA_STRATEGY_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <MstngEaCommon\Strategy\EaWaveAnalyzer.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategyDecision.mqh>

/**
 * MN1→W1→D1→H4→H1の分析リソースを所有するH1専用アダプター。
 * Entryの実行周期・バー消費はControllerが管理し、トレイル分析と分離する。
 */
class H1EaStrategy : public EaWaveAnalyzer {
public:
    /**
     * 分析とハンドルを解放する。
     */
    ~H1EaStrategy() {
        this.destroy();
    }

    /**
     * H1固定で既存Profileのハンドル構成を準備する。
     *
     * @param fromSymbol 対象シンボル。
     * @return 初期化に成功した場合true。
     */
    bool initialize(const string fromSymbol) {
        this.destroy();

        if (!this.initializeHistory(fromSymbol, PERIOD_H1)) {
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
    bool analyze(H1EaStrategySnapshot &fromSnapshot) {
        fromSnapshot.reset();
        datetime barTime = 0;
        if (!this.beginAnalysis(barTime)
                || !this.createAnalysis(Mtf3In3H1Policy::getAnalysisStartTimeFrame())
                || !this.runAnalysis(barTime)) {
            return false;
        }

        H1EaStrategyDecision decision;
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
    bool evaluate(const int fromPreviousCount, H1EaStrategySnapshot &fromSnapshot) {
        if (!this.isPrepared) {
            this.lastError = "ANALYSIS_NOT_PREPARED";

            return false;
        }

        this.isPrepared = false;
        H1EaStrategyDecision decision;
        bool isSucceeded = decision.evaluate(
            this.elliotAll, fromPreviousCount, fromSnapshot
        );

        this.lastError = "";

        if (!isSucceeded) {
            this.lastError = fromSnapshot.reasonCode;
        }

        return isSucceeded;
    }

    /**
     * 分析とハンドルを順に解放する。
     */
    void destroy() {
        this.destroyAnalysis();
    }
};

#endif
