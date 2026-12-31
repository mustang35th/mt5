//+------------------------------------------------------------------+
//|                                  M5ObservationStrengthMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_STRENGTH_MAPPER_MQH
#define MSTNG_M5_OBSERVATION_STRENGTH_MAPPER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPeriodData.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaEvaluator.mqh>

/**
 * 保存観測に同時刻の通貨強弱を割り当て、同じ参照元の直前M5と比較する。
 * 検索位置は呼び出し側の反映区間内でのみ引き継ぐ。
 */
class M5ObservationStrengthMapper {
public:
    /**
     * 同時刻の履歴だけを割り当て、300秒前が欠けている場合は比較しない。
     * 通貨強弱の集計IDは観測Run IDと結合せず、そのまま出典として保持する。
     *
     * @return 次の観測の検索に使う直前M5の位置。未取得時は-1。
     */
    static int applyStrengthPoint(const CurrencyStrengthPairRankPoint &fromPoints[],
            const int fromStartIndex, const datetime fromTime, M5ObservationHistoryStrength &fromStrength,
            const int fromHintIndex = -1) {
        fromStrength.longMedium.clear();
        fromStrength.mediumShort.clear();
        fromStrength.sourceMode = "";
        fromStrength.runId = 0;
        fromStrength.barTime = 0;
        fromStrength.updatedAt = 0;
        fromStrength.status = "未記録";
        if (!M5BarTime::isBarTime(fromTime)) {
            return -1;
        }

        int currentIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex,
            fromTime, fromHintIndex);
        if (currentIndex < 0 || fromPoints[currentIndex].runId <= 0
                || (fromPoints[currentIndex].sourceMode != "LIVE" && fromPoints[currentIndex].sourceMode != "TESTER")) {
            return -1;
        }

        datetime previousTime = M5BarTime::getPreviousBarTime(fromTime);
        int previousIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex,
            previousTime, currentIndex);
        if (previousIndex < 0 || fromPoints[previousIndex].sourceMode != fromPoints[currentIndex].sourceMode) {
            previousTime = 0;
        }

        CurrencyStrengthPairRankPoint previous;
        previous.reset();
        if (previousTime > 0) {
            previous = fromPoints[previousIndex];
        }

        fillStrengthPeriod(fromPoints[currentIndex], previous, previousTime, true, fromStrength.longMedium);
        fillStrengthPeriod(fromPoints[currentIndex], previous, previousTime, false, fromStrength.mediumShort);

        fromStrength.sourceMode = fromPoints[currentIndex].sourceMode;
        fromStrength.runId = fromPoints[currentIndex].runId;
        fromStrength.barTime = fromPoints[currentIndex].m5BarTime;
        fromStrength.updatedAt = fromPoints[currentIndex].updatedAt;
        if (fromStrength.longMedium.valid || fromStrength.mediumShort.valid) {
            fromStrength.status = "取得済み";
        }

        return previousIndex;
    }

private:
    /**
     * 順位1～8を検証し、同じ参照元の直前M5に対する順位差の増減を求める。
     * 同順位による差0や前M5比0も、有効な数値として保持する。
     */
    static void fillStrengthPeriod(const CurrencyStrengthPairRankPoint &fromCurrent,
            const CurrencyStrengthPairRankPoint &fromPrevious, const datetime fromPreviousTime,
            const bool fromLongMedium, CurrencyStrengthPeriodData &fromPeriod) {
        if (!CurrencyStrengthRankDeltaEvaluator::evaluatePointGap(fromCurrent, fromCurrent.m5BarTime,
                fromLongMedium, fromPeriod.baseRank, fromPeriod.quoteRank, fromPeriod.gap)) {
            return;
        }

        fromPeriod.valid = true;
        int previousGap = 0;
        if (fromPreviousTime <= 0 || !CurrencyStrengthRankDeltaEvaluator::getGap(
                fromPrevious, fromPreviousTime, fromLongMedium, previousGap)) {
            return;
        }

        fromPeriod.comparable = true;
        fromPeriod.delta = CurrencyStrengthRankDeltaEvaluator::calculateDelta(fromPeriod.gap, previousGap);
    }
};

#endif // MSTNG_M5_OBSERVATION_STRENGTH_MAPPER_MQH
