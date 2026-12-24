//+------------------------------------------------------------------+
//|                                          EaStrategyEvaluator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_STRATEGY_EVALUATOR_MQH
#define MSTNG_EA_STRATEGY_EVALUATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>

/**
 * 判定用の戦略を所有し、採用分析をコピーし終えるまで保持する。
 * 途中で処理を抜けた場合も生成済みの戦略は一度だけ解放する。
 */
class EaStrategyEvaluator {
public:
    /**
     * 各時間足のFactoryで作成した戦略を引き取る。
     */
    EaStrategyEvaluator(ExpertAdvisorMTF_3in3 *fromStrategy) {
        this.strategy = fromStrategy;
    }

    /**
     * 判定終了前の早期終了でも所有物を解放する。
     */
    ~EaStrategyEvaluator() {
        this.release();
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
