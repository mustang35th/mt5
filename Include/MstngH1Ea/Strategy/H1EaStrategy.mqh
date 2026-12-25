//+------------------------------------------------------------------+
//|                                                 H1EaStrategy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_STRATEGY_MQH
#define MSTNGH1EA_STRATEGY_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <MstngEaCommon\Strategy\EaIndicatorWaveAnalyzer.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategyDecision.mqh>

/**
 * MN1→W1→D1→H4→H1の分析リソースを所有するH1専用アダプター。
 * Entryの実行周期・バー消費はControllerが管理し、トレイル分析と分離する。
 */
class H1EaStrategy : public EaIndicatorWaveAnalyzer {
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

        if (this.indicator.enabled && !this.strengthLoader.initialize(this.indicator, fromSymbol, this.lastError)) {
            return false;
        }

        return this.initializeAnalysis(fromSymbol, PERIOD_H1);
    }

    /**
     * shift 0を変更せず分析し、Judge前のキーを取り出す。
     *
     * @param fromSnapshot 分析結果の格納先。
     * @return 分析成功の場合true。失敗は回数を消費しない。
     */
    bool analyze(H1EaStrategySnapshot &fromSnapshot) {
        H1EaStrategyDecision decision(this.indicator.enabled, this.indicator.directionCorrectionEnabled);

        return this.analyzeSnapshot(fromSnapshot, decision, Mtf3In3H1Policy::getAnalysisStartTimeFrame())
            && this.prepareEntryStrength(fromSnapshot.h1BarTime, fromSnapshot.reasonCode);
    }

    /**
     * 順位が未取得でも保有取引のトレイル分析は継続する。
     */
    bool analyzeForTrail(H1EaStrategySnapshot &fromSnapshot) {
        H1EaStrategyDecision decision;

        return this.analyzeSnapshot(fromSnapshot, decision, Mtf3In3H1Policy::getAnalysisStartTimeFrame(), false);
    }

    /**
     * 直前の分析に保存済み回数を適用し、既存戦略を1回だけ実行する。
     *
     * @param fromPreviousCount このキーの保存済み回数。
     * @param fromSnapshot analyzeが返したスナップショット。
     * @return Judgeを評価できた場合true。
     */
    bool evaluate(const int fromPreviousCount, H1EaStrategySnapshot &fromSnapshot) {
        H1EaStrategyDecision decision(this.indicator.enabled, this.indicator.directionCorrectionEnabled);

        return this.evaluateSnapshot(fromPreviousCount, fromSnapshot, decision);
    }

    /**
     * 分析とハンドルを順に解放する。
     */
    void destroy() {
        this.strengthLoader.destroy();
        this.destroyAnalysis();
    }
};

#endif
