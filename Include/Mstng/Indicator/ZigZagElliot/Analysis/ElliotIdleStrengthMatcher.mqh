//+------------------------------------------------------------------+
//|                                    ElliotIdleStrengthMatcher.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_IDLE_STRENGTH_MATCHER_MQH
#define MSTNG_ELLIOT_IDLE_STRENGTH_MATCHER_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionInfo.mqh>

/**
 * 直前の分析と今回の通貨強弱が同じ判定入力かを照合する。
 * 順位や方向の取得・更新は行わない。
 */
class ElliotIdleStrengthMatcher {
public:
    /**
     * 順位取得は毎回実施し、同じ取得元・同じ判定入力の場合だけ波動を再利用する。
     */
    static bool matches(const CurrencyStrengthExecutionInfo &fromLeft, const CurrencyStrengthExecutionInfo &fromRight) {
        if (fromLeft.status != fromRight.status || fromLeft.targetM5BarTime != fromRight.targetM5BarTime
                || fromLeft.calculationVersion != fromRight.calculationVersion
                || fromLeft.sourceMode != fromRight.sourceMode || fromLeft.sourceFileName != fromRight.sourceFileName
                || fromLeft.longMediumGapDirectionFilterEnabled != fromRight.longMediumGapDirectionFilterEnabled
                || fromLeft.mediumShortGapDirectionFilterEnabled != fromRight.mediumShortGapDirectionFilterEnabled
                || fromLeft.gapDirectionMailEnabled != fromRight.gapDirectionMailEnabled
                || !sameGap(fromLeft.longMediumGapDirection, fromRight.longMediumGapDirection)
                || !sameGap(fromLeft.mediumShortGapDirection, fromRight.mediumShortGapDirection)) {
            return false;
        }

        if (fromRight.status == CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED) {
            return true;
        }

        if (!fromRight.isExactM5Bar() || !fromLeft.isExactM5Bar()
                || !fromRight.hasAllCurrencyRanks() || !fromLeft.hasAllCurrencyRanks()
                || fromLeft.pairRankInfo.runId != fromRight.pairRankInfo.runId
                || fromLeft.pairRankInfo.updatedAt != fromRight.pairRankInfo.updatedAt
                || fromLeft.pairRankInfo.baseCurrency != fromRight.pairRankInfo.baseCurrency
                || fromLeft.pairRankInfo.quoteCurrency != fromRight.pairRankInfo.quoteCurrency) {
            return false;
        }

        for (int i = 0; i < fromRight.currencyRankCount; i++) {
            if (fromLeft.currencyRankInfos[i].currencyName != fromRight.currencyRankInfos[i].currencyName
                    || fromLeft.currencyRankInfos[i].longMediumTermAverageRank != fromRight.currencyRankInfos[i].longMediumTermAverageRank
                    || fromLeft.currencyRankInfos[i].mediumShortTermAverageRank != fromRight.currencyRankInfos[i].mediumShortTermAverageRank) {
                return false;
            }
        }

        return true;
    }

private:
    /**
     * 順位差の待機中は再利用せず、方向が同じでも変化前後の値と時刻を比較する。
     */
    static bool sameGap(const CurrencyStrengthRankGapDirectionInfo &fromLeft, const CurrencyStrengthRankGapDirectionInfo &fromRight) {
        return !fromLeft.waiting && !fromRight.waiting && fromLeft.enabled == fromRight.enabled
            && fromLeft.currentAvailable == fromRight.currentAvailable && fromLeft.hasPrevious == fromRight.hasPrevious
            && fromLeft.direction == fromRight.direction && fromLeft.currentGap == fromRight.currentGap
            && fromLeft.previousGap == fromRight.previousGap && fromLeft.lastChangeAvailable == fromRight.lastChangeAvailable
            && fromLeft.lastChangeBeforeGap == fromRight.lastChangeBeforeGap
            && fromLeft.lastChangeAfterGap == fromRight.lastChangeAfterGap
            && fromLeft.targetM5BarTime == fromRight.targetM5BarTime && fromLeft.directionChangedAt == fromRight.directionChangedAt;
    }
};

#endif // MSTNG_ELLIOT_IDLE_STRENGTH_MATCHER_MQH
