//+------------------------------------------------------------------+
//|                                                 M5EaStrategy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_STRATEGY_MQH
#define MSTNGM5EA_STRATEGY_MQH

#include <MstngEaCommon\Strategy\EaWaveAnalyzer.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>
#include <MstngM5Ea\Strategy\M5EaCurrencyStrengthLoader.mqh>
#include <MstngM5Ea\Strategy\M5EaStrategyDecision.mqh>

/**
 * MN1→W1→D1→H4→H1→M15→M5の分析リソースを所有するM5専用アダプター。
 * Entryの実行周期・バー消費はControllerが管理し、トレイル分析と分離する。
 */
class M5EaStrategy : public EaWaveAnalyzer {
public:
    /**
     * 分析とハンドルを解放する。
     */
    ~M5EaStrategy() {
        this.destroy();
    }

    /**
     * M5固定で既存Profileのハンドル構成と判定設定を準備する。
     *
     * @param fromConfig 検証済みM5 EA設定。
     * @return 初期化に成功した場合true。
     */
    bool initialize(const M5EaConfig &fromConfig) {
        this.destroy();
        this.currencyStrengthMinimumRankDifference = fromConfig.currencyStrengthMinimumRankDifference;

        if (this.currencyStrengthMinimumRankDifference < 1 || this.currencyStrengthMinimumRankDifference > 7
                || !this.initializeHistory(fromConfig.symbolName, PERIOD_M5)) {
            this.lastError = "ANALYSIS_CONFIGURATION_INVALID";

            return false;
        }

        if (!this.strengthLoader.initialize(fromConfig, this.marketContext.symbolName, this.lastError)) {
            this.destroy();

            return false;
        }

        return this.initializeHandles();
    }

    /**
     * 同じM5枠の通貨強弱と波動をそろえ、エントリー評価を準備する。
     */
    bool analyze(M5EaStrategySnapshot &fromSnapshot) {
        return this.analyzeCore(fromSnapshot, true);
    }

    /**
     * 通貨強弱の取得状態から独立して、保有ポジションの保護用に分析する。
     * この結果ではevaluateを許可しない。
     */
    bool analyzeForTrail(M5EaStrategySnapshot &fromSnapshot) {
        return this.analyzeCore(fromSnapshot, false);
    }

    /**
     * 直前の分析に保存済み回数を適用し、既存戦略を1回だけ実行する。
     *
     * @param fromPreviousCount このキーの保存済み回数。
     * @param fromSnapshot analyzeが返したスナップショット。
     * @return Judgeを評価できた場合true。
     */
    bool evaluate(const int fromPreviousCount, M5EaStrategySnapshot &fromSnapshot) {
        if (!this.isPrepared) {
            this.lastError = "ANALYSIS_NOT_PREPARED";

            return false;
        }

        this.isPrepared = false;
        M5EaStrategyDecision decision;
        bool isSucceeded = decision.evaluate(
            this.elliotAll, fromPreviousCount, fromSnapshot,
            this.currencyStrengthMinimumRankDifference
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
        this.strengthLoader.destroy();
    }

private:
    /**
     * shift 0を変更せず分析し、Judge前のキーを取り出す。
     *
     * @param fromSnapshot 分析結果の格納先。
     * @return 分析成功の場合true。失敗は回数を消費しない。
     */
    bool analyzeCore(M5EaStrategySnapshot &fromSnapshot, const bool fromForEntry) {
        fromSnapshot.reset();
        datetime barTime = 0;
        if (!this.beginAnalysis(barTime)) {
            return false;
        }

        CurrencyStrengthExecutionInfo executionInfo;
        executionInfo.reset();
        if (fromForEntry && !this.strengthLoader.load(this.marketContext, this.lastError, barTime, executionInfo)) {
            fromSnapshot.barTime = barTime;
            fromSnapshot.reasonCode = this.lastError;

            return false;
        }

        if (!this.createAnalysis(PERIOD_MN1)) {
            return false;
        }

        this.elliotAll.isCurrencyStrengthEntryFilterEnabled = fromForEntry && this.strengthLoader.isEnabled();
        this.elliotAll.setCurrencyStrengthExecutionInfo(executionInfo);

        if (!this.runAnalysis(barTime)) {
            return false;
        }

        M5EaStrategyDecision decision;
        bool isAnalysisPrepared = decision.prepare(this.elliotAll, barTime, fromSnapshot);
        this.isPrepared = fromForEntry && isAnalysisPrepared;
        this.lastError = "";

        if (!isAnalysisPrepared) {
            this.lastError = fromSnapshot.reasonCode;
        }

        return isAnalysisPrepared;
    }

    /** M5通貨強弱の取得とリソース管理。 */
    M5EaCurrencyStrengthLoader strengthLoader;

    /** 両期間の順位差または端順位条件に使用する最低差。 */
    int currencyStrengthMinimumRankDifference;
};

#endif
