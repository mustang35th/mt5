//+------------------------------------------------------------------+
//|                                     M15ElliotEmaSortDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ELLIOT_M15_ELLIOT_EMA_SORT_DECISION_MQH
#define MSTNG_ELLIOT_M15_ELLIOT_EMA_SORT_DECISION_MQH

#include <Mstng\Elliot\Decision\ElliotEmaSortDecisionBase.mqh>

/**
 * M15 Elliott・EMA200方向ソート判定結果。
 */
class M15ElliotEmaSortResult {
public:
    /** 判定に必要な分析結果が揃っている場合true。 */
    bool isEvaluated;

    /** M15最新Waveの方向一致ランク。 */
    int m15WaveDirectionRank;

    /** M15 EMA200の方向一致ランク。 */
    int m15EmaDirectionRank;

    /** H1最新Waveの方向一致ランク。 */
    int h1WaveDirectionRank;

    /** H1 EMA200の方向一致ランク。 */
    int h1EmaDirectionRank;

    /** H4最新Waveの方向一致ランク。 */
    int h4WaveDirectionRank;

    /** H4 EMA200の方向一致ランク。 */
    int h4EmaDirectionRank;

    /** D1 EMA200の方向一致ランク。 */
    int d1EmaDirectionRank;

    /**
     * 未判定状態で初期化する。
     */
    M15ElliotEmaSortResult() {
        this.reset();
    }

    /**
     * 全フィールドを未判定状態へ戻す。
     */
    void reset() {
        this.isEvaluated = false;
        this.m15WaveDirectionRank = 0;
        this.m15EmaDirectionRank = 0;
        this.h1WaveDirectionRank = 0;
        this.h1EmaDirectionRank = 0;
        this.h4WaveDirectionRank = 0;
        this.h4EmaDirectionRank = 0;
        this.d1EmaDirectionRank = 0;
    }
};

/**
 * M15一覧専用のElliott最新Wave方向とEMA200方向を判定するクラス。
 *
 * M15、H1、H4、D1の順に現在の売買方向との一致を評価し、
 * 現在足の逆行を上位足の一致で相殺しない辞書順を提供する。
 */
class M15ElliotEmaSortDecision : public ElliotEmaSortDecisionBase {
public:
    /**
     * M15 Elliott・EMA200方向ソート結果を生成する。
     *
     * @param fromElliotAll 複数時間足のElliott分析結果。
     * @param fromResult 判定結果の格納先。
     */
    void evaluate(
        ElliotAll *fromElliotAll,
        M15ElliotEmaSortResult &fromResult
    ) {
        fromResult.reset();
        if (fromElliotAll == NULL) {
            return;
        }

        Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
        if (elliotM15 == NULL) {
            return;
        }

        this.evaluate(fromElliotAll, elliotM15.isBuy, fromResult);
    }

    /**
     * 指定した基準方向に対するM15 Elliott・EMA200ソート結果を生成する。
     *
     * @param fromElliotAll 複数時間足のElliott分析結果。
     * @param fromIsBuy 一覧の基準方向がBUYの場合true。
     * @param fromResult 判定結果の格納先。
     */
    void evaluate(
        ElliotAll *fromElliotAll,
        const bool fromIsBuy,
        M15ElliotEmaSortResult &fromResult
    ) {
        fromResult.reset();

        if (!this.isAnalysisReady(fromElliotAll)) {
            return;
        }

        Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
        Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
        Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);

        if (elliotD1 == NULL || !this.areWavesReady(elliotM15, elliotH1, elliotH4)) {
            return;
        }

        bool isBuy = fromIsBuy;

        this.setDirectionRanks(elliotM15, isBuy,
            fromResult.m15WaveDirectionRank, fromResult.m15EmaDirectionRank);
        this.setDirectionRanks(elliotH1, isBuy,
            fromResult.h1WaveDirectionRank, fromResult.h1EmaDirectionRank);
        this.setDirectionRanks(elliotH4, isBuy,
            fromResult.h4WaveDirectionRank, fromResult.h4EmaDirectionRank);
        fromResult.d1EmaDirectionRank =
            this.getEmaDirectionRank(elliotD1, isBuy);
        fromResult.isEvaluated = true;
    }

    /**
     * 2つのM15 Elliott・EMA200方向ソート結果を比較する。
     *
     * @param fromLeftResult 左側の判定結果。
     * @param fromRightResult 右側の判定結果。
     * @return 左側を前にする場合-1、同順位の場合0、右側を前にする場合1。
     */
    int compare(
        M15ElliotEmaSortResult &fromLeftResult,
        M15ElliotEmaSortResult &fromRightResult
    ) {
        int compareResult = this.compareEvaluated(fromLeftResult.isEvaluated, fromRightResult.isEvaluated);
        if (compareResult != 0) {
            return compareResult;
        }

        compareResult = this.compareDirectionRanks(
            fromLeftResult.m15WaveDirectionRank, fromRightResult.m15WaveDirectionRank,
            fromLeftResult.m15EmaDirectionRank, fromRightResult.m15EmaDirectionRank);
        if (compareResult != 0) {
            return compareResult;
        }

        compareResult = this.compareDirectionRanks(
            fromLeftResult.h1WaveDirectionRank, fromRightResult.h1WaveDirectionRank,
            fromLeftResult.h1EmaDirectionRank, fromRightResult.h1EmaDirectionRank);
        if (compareResult != 0) {
            return compareResult;
        }

        compareResult = this.compareDirectionRanks(
            fromLeftResult.h4WaveDirectionRank, fromRightResult.h4WaveDirectionRank,
            fromLeftResult.h4EmaDirectionRank, fromRightResult.h4EmaDirectionRank);
        if (compareResult != 0) {
            return compareResult;
        }

        return this.compareRank(
            fromLeftResult.d1EmaDirectionRank,
            fromRightResult.d1EmaDirectionRank
        );
    }
};

#endif // MSTNG_ELLIOT_M15_ELLIOT_EMA_SORT_DECISION_MQH
