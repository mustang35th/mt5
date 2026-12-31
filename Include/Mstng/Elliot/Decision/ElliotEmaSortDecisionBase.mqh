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
