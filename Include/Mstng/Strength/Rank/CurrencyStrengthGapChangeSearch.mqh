//+------------------------------------------------------------------+
//|                              CurrencyStrengthGapChangeSearch.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_GAP_CHANGE_SEARCH_MQH
#define MSTNG_CURRENCY_STRENGTH_GAP_CHANGE_SEARCH_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthAllRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryCache.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaEvaluator.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionInfo.mqh>

/**
 * 対象時刻の直前から連続するM5を最大30日遡り、直近の順位差変化を求める。
 * 直前足を読めない間は取得待ち。それより古い欠測は方向不明として打ち切る。
 */
class CurrencyStrengthGapChangeSearch {
public:
    /**
     * 現在順位は呼出元で設定した値を使い、現在以降のDB行は参照しない。
     * @param fromStartIndex キャッシュ内で有効な先頭位置。
     * @param fromKeepChange ペア履歴で変化前後の順位差も記録する場合true。
     */
    template<typename Point>
    static void resolve(const Point &fromPoints[], const int fromStartIndex,
            const bool fromLongMedium, const string fromBaseCurrency, const string fromQuoteCurrency,
            const bool fromKeepChange, CurrencyStrengthRankGapDirectionInfo &fromResult) {
        int total = ArraySize(fromPoints);
        if (fromStartIndex < 0 || fromStartIndex >= total) {
            return;
        }

        datetime newerTime = fromResult.targetM5BarTime;
        datetime previousTime = newerTime - M5_BAR_SECONDS;
        int previousIndex = CurrencyStrengthHistoryCache::lowerBound(fromPoints, fromStartIndex, previousTime);
        if (previousIndex >= total || fromPoints[previousIndex].m5BarTime != previousTime) {
            return;
        }

        datetime firstTime = CurrencyStrengthHistoryTime::displayStart(newerTime, 30, M5_BAR_SECONDS);
        int newerGap = fromResult.currentGap;

        for (int i = previousIndex; i >= fromStartIndex; i--) {
            datetime olderTime = fromPoints[i].m5BarTime;
            int olderGap = 0;
            if (olderTime < firstTime || olderTime != newerTime - M5_BAR_SECONDS
                    || !readGap(fromPoints[i], fromBaseCurrency, fromQuoteCurrency, olderGap, fromLongMedium)) {
                return;
            }

            if (i == previousIndex) {
                fromResult.hasPrevious = true;
                fromResult.previousGap = olderGap;
                fromResult.waiting = false;
            }

            int delta = CurrencyStrengthRankDeltaEvaluator::calculateDelta(newerGap, olderGap);
            if (delta != 0) {
                fromResult.direction = CurrencyStrengthRankDeltaEvaluator::directionForDelta(delta, 0);
                fromResult.directionChangedAt = newerTime;
                if (fromKeepChange) {
                    fromResult.lastChangeAvailable = true;
                    fromResult.lastChangeBeforeGap = olderGap;
                    fromResult.lastChangeAfterGap = newerGap;
                }

                return;
            }

            newerTime = olderTime;
            newerGap = olderGap;
        }
    }

private:
    /**
     * 通貨ペアが確定済みの履歴から順位差を取得する。
     */
    static bool readGap(const CurrencyStrengthPairRankPoint &fromPoint,
            const string fromBaseCurrency, const string fromQuoteCurrency,
            int &fromGap, const bool fromLongMedium) {
        return CurrencyStrengthRankDeltaEvaluator::getGap(
            fromPoint, fromPoint.m5BarTime, fromLongMedium, fromGap);
    }

    /**
     * 対象ペアの選択期間の順位だけを検証して順位差を取得する。
     */
    static bool readGap(const CurrencyStrengthAllRankPoint &fromPoint,
            const string fromBaseCurrency, const string fromQuoteCurrency,
            int &fromGap, const bool fromLongMedium) {
        int baseRank = fromPoint.getLongMediumRank(fromBaseCurrency);
        int quoteRank = fromPoint.getLongMediumRank(fromQuoteCurrency);
        if (!fromLongMedium) {
            baseRank = fromPoint.getMediumShortRank(fromBaseCurrency);
            quoteRank = fromPoint.getMediumShortRank(fromQuoteCurrency);
        }

        if (fromPoint.runId <= 0 || !CurrencyStrengthRankDeltaEvaluator::validRanks(baseRank, quoteRank)) {
            return false;
        }

        fromGap = CurrencyStrengthRankDeltaEvaluator::calculateGap(baseRank, quoteRank);

        return true;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_GAP_CHANGE_SEARCH_MQH
