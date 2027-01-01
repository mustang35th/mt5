//+------------------------------------------------------------------+
//|                                 CurrencyStrengthHistoryCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_HISTORY_CACHE_MQH
#define MSTNG_CURRENCY_STRENGTH_HISTORY_CACHE_MQH

/**
 * M5時刻の昇順に並ぶ順位履歴を扱う。先頭の期限切れ領域は検索しない。
 */
class CurrencyStrengthHistoryCache {
public:
    /**
     * 指定時刻以降の先頭位置を返す。該当なしは配列長。
     */
    template<typename Point>
    static int lowerBound(const Point &fromPoints[], const int fromStart, const datetime fromTime) {
        int leftIndex = fromStart;
        int rightIndex = ArraySize(fromPoints);

        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (fromPoints[middleIndex].m5BarTime < fromTime) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }

    /**
     * 期限切れが1日分または有効件数以上になった時だけ配列を詰める。
     */
    template<typename Point>
    static void compact(Point &fromPoints[], int &fromStart) {
        if (fromStart <= 0) {
            return;
        }

        int nextCount = ArraySize(fromPoints) - fromStart;
        if (nextCount <= 0) {
            ArrayFree(fromPoints);
            fromStart = 0;

            return;
        }

        if (fromStart < 288 && fromStart < nextCount) {
            return;
        }

        for (int i = 0; i < nextCount; i++) {
            fromPoints[i] = fromPoints[fromStart + i];
        }

        if (ArrayResize(fromPoints, nextCount) != nextCount) {
            // 縮小失敗時は後ろから元の位置へ戻す。
            for (int i = nextCount - 1; i >= 0; i--) {
                fromPoints[fromStart + i] = fromPoints[i];
            }

            return;
        }

        fromStart = 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_HISTORY_CACHE_MQH
