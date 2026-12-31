//+------------------------------------------------------------------+
//|                                          EaStrategyEvaluator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_STRATEGY_EVALUATOR_MQH
#define MSTNG_EA_STRATEGY_EVALUATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionPolicy.mqh>
#include <MstngEaCommon\Strategy\EaStrategyDecisionValidator.mqh>

/**
 * 判定用の戦略を所有し、採用分析をコピーし終えるまで保持する。
 * 途中で処理を抜けた場合も生成済みの戦略は一度だけ解放する。
 */
class EaStrategyEvaluator {
public:
    /**
     * 各時間足のFactoryで作成した戦略を引き取る。
     */
    EaStrategyEvaluator(ExpertAdvisorMTF_3in3 *fromStrategy = NULL) {
        this.strategy = fromStrategy;
    }

    /**
     * 判定終了前の早期終了でも所有物を解放する。
     */
    ~EaStrategyEvaluator() {
        this.release();
    }

    /**
     * 検証済みの元分析で回数を復元し、戦略を生成して評価する。
     * @return 解放まで参照できる判定結果。失敗時はNULL。
     */
    template<typename Snapshot>
    ExpertAdvisorMTF_3in3 *evaluate(const EaStrategyDecisionPolicy &fromPolicy, ElliotAll *fromElliotAll,
            SignalCount &fromSignalCount, const int fromPreviousCount, Snapshot &fromSnapshot) {
        if (!EaStrategyDecisionValidator::restoreSignalCount(fromSignalCount, fromPreviousCount, fromSnapshot)) {
            return NULL;
        }

        this.release();
        this.strategy = fromPolicy.create(fromSignalCount.marketContext, fromElliotAll.isCurrencyStrengthEntryFilterEnabled);
        if (!this.analyze(fromElliotAll, fromSignalCount, fromSnapshot)) {
            return NULL;
        }

        return this.strategy;
    }

    /**
     * 復元済み回数で初回エントリーを判定する。Judge不成立も判定成功に含める。
     */
    template<typename Snapshot>
    bool analyze(ElliotAll *fromElliotAll, SignalCount &fromSignalCount, Snapshot &fromSnapshot) {
        if (this.strategy == NULL) {
            fromSnapshot.reasonCode = "STRATEGY_UNAVAILABLE";

            return false;
        }

        this.strategy.analyze(fromElliotAll, GetPointer(fromSignalCount), 1, EA_CSV_DISABLED);
        fromSnapshot.alertResult = this.strategy.getAlertResult();

        return true;
    }

    /**
     * 補正後の値を取得し終えた時点で戦略を解放する。
     */
    void release() {
        if (this.strategy != NULL) {
            delete this.strategy;
            this.strategy = NULL;
        }
    }

private:
    /** 判定中に所有する戦略。 */
    ExpertAdvisorMTF_3in3 *strategy;
};

#endif // MSTNG_EA_STRATEGY_EVALUATOR_MQH
