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
     * 直前の検索位置と足間隔から候補を検査し、不一致なら二分探索する。
     * 欠測したM5は補間しない。
     */
    template<typename Point>
    static int findExact(const Point &fromPoints[], const int fromStart, const datetime fromM5BarTime,
            const int fromPreviousPointIndex, const int fromSeconds) {
        int leftIndex = fromStart;
        int rightIndex = ArraySize(fromPoints) - 1;

        if (fromPreviousPointIndex > leftIndex && fromPreviousPointIndex <= rightIndex) {
            if (fromPoints[fromPreviousPointIndex - 1].m5BarTime == fromM5BarTime) {
                return fromPreviousPointIndex - 1;
            }

            long timeDifference = (long)fromPoints[fromPreviousPointIndex].m5BarTime
                - (long)fromM5BarTime;
            if (fromSeconds > 0 && timeDifference > fromSeconds
                    && timeDifference % fromSeconds == 0) {
                long pointOffset = timeDifference / fromSeconds;
                if (pointOffset <= fromPreviousPointIndex - leftIndex) {
                    int candidateIndex = fromPreviousPointIndex - (int)pointOffset;
                    if (fromPoints[candidateIndex].m5BarTime == fromM5BarTime) {
                        return candidateIndex;
                    }
                }
            }
        }

        int index = lowerBound(fromPoints, fromStart, fromM5BarTime);
        if (index > rightIndex || fromPoints[index].m5BarTime != fromM5BarTime) {
            return -1;
        }

        return index;
    }

    /**
     * 末尾を差し替えるための領域を確保する。件数が同じ場合は再確保しない。
     */
    template<typename Point>
    static bool resizeTail(Point &fromCache[], const int fromRequired, const int fromReserve) {
        return ArraySize(fromCache) == fromRequired
            || ArrayResize(fromCache, fromRequired, fromReserve) == fromRequired;
    }

    /**
     * 先頭の保持分を残して検索結果で末尾を置き換える。確保失敗時は書き込まない。
     */
    template<typename Point>
    static bool replaceTail(Point &fromCache[], const int fromIndex, const Point &fromRows[], const int fromReserve) {
        int previous = ArraySize(fromCache);
        int count = ArraySize(fromRows);
        int required = fromIndex + count;
        if (!resizeTail(fromCache, required, fromReserve)) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            int index = fromIndex + i;
            if (index < previous && fromCache[index].isSame(fromRows[i])) {
                continue;
            }

            fromCache[index] = fromRows[i];
        }

        return true;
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
