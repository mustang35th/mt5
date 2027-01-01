//+------------------------------------------------------------------+
//|                                    ElliotEmaSortDecisionBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_EMA_SORT_DECISION_BASE_MQH
#define MSTNG_ELLIOT_EMA_SORT_DECISION_BASE_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 波動とEMAの方向を売買方向に対する順位に変換する。
 */
class ElliotEmaSortDecisionBase {
protected:
    /**
     * 順位付けの前に複数時間足の分析が完了しているか確認する。
     */
    bool isAnalysisReady(ElliotAll *fromElliotAll) {
        return fromElliotAll != NULL && fromElliotAll.isAnalysisSucceeded;
    }

    /**
     * 波動方向として比較する3つの時間足だけ最新Waveを必須とする。
     */
    bool areWavesReady(Elliot *fromBase, Elliot *fromHigher, Elliot *fromHighest) {
        return fromBase != NULL && fromHigher != NULL && fromHighest != NULL
            && fromBase.getLatestWave() != NULL
            && fromHigher.getLatestWave() != NULL
            && fromHighest.getLatestWave() != NULL;
    }

    /**
     * 同じ時間足の波動とEMA200の順位を設定する。
     */
    void setDirectionRanks(Elliot *fromElliot, const bool fromIsBuy, int &fromWaveRank, int &fromEmaRank) {
        fromWaveRank = this.getWaveDirectionRank(fromElliot, fromIsBuy);
        fromEmaRank = this.getEmaDirectionRank(fromElliot, fromIsBuy);
    }

    /**
     * 評価済みの結果を未評価の結果より前に並べる。
     */
    int compareEvaluated(const bool fromLeft, const bool fromRight) {
        return this.compareRank((int)fromLeft, (int)fromRight);
    }

    /**
     * 同じ時間足では波動順位を優先し、同順位のときだけEMA200順位を比較する。
     */
    int compareDirectionRanks(const int fromLeftWave, const int fromRightWave,
            const int fromLeftEma, const int fromRightEma) {
        int result = this.compareRank(fromLeftWave, fromRightWave);
        if (result != 0) {
            return result;
        }

        return this.compareRank(fromLeftEma, fromRightEma);
    }

    /**
     * 最新Waveが売買方向と一致するかランク化する。
     *
     * @param fromElliot 判定対象のElliot。
     * @param fromIsBuy BUY方向の場合true。
     * @return 一致する場合2、不一致の場合0。
     */
    int getWaveDirectionRank(Elliot *fromElliot, bool fromIsBuy) {
        if (fromElliot == NULL) {
            return 0;
        }

        Wave *latestWave = fromElliot.getLatestWave();

        if (latestWave == NULL) {
            return 0;
        }

        if (latestWave.isUptrend == fromIsBuy) {
            return 2;
        }

        return 0;
    }

    /**
     * EMA200が売買方向と一致するかランク化する。
     *
     * @param fromElliot 判定対象のElliot。
     * @param fromIsBuy BUY方向の場合true。
     * @return 一致する場合2、NONEの場合1、反対方向の場合0。
     */
    int getEmaDirectionRank(Elliot *fromElliot, bool fromIsBuy) {
        if (fromElliot == NULL) {
            return 0;
        }

        string emaDirection =
            fromElliot.oscillator.ema200.getBuySellLabel();

        if (emaDirection == "NONE") {
            return 1;
        }

        if (fromIsBuy && emaDirection == "BUY") {
            return 2;
        }

        if (!fromIsBuy && emaDirection == "SELL") {
            return 2;
        }

        return 0;
    }

    /**
     * ランクを降順で比較する。
     *
     * @param fromLeftRank 左側ランク。
     * @param fromRightRank 右側ランク。
     * @return 左側を前にする場合-1、同順位の場合0、右側を前にする場合1。
     */
    int compareRank(int fromLeftRank, int fromRightRank) {
        if (fromLeftRank > fromRightRank) {
            return -1;
        }

        if (fromLeftRank < fromRightRank) {
            return 1;
        }

        return 0;
    }
};

#endif // MSTNG_ELLIOT_EMA_SORT_DECISION_BASE_MQH
