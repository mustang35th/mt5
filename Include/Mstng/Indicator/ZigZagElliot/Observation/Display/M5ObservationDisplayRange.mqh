//+------------------------------------------------------------------+
//|                                    M5ObservationDisplayRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH
#define MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>

/**
 * 保存観測の可視範囲と表示用M5枠を計算する。
 * 表示足の時間境界・表示件数制限・既知時刻による未来枠除外を一か所で管理する。
 */
class M5ObservationDisplayRange {
public:
    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。上位足は表示足を分断しない。
     * @param fromSelectedBar 上限超過時に読込範囲の中心にする足。0は直近側を優先する。
     * @param fromTiming 任意の更新計測。価格系列とチャート情報の取得時間を分離する。
     */
    static bool getVisibleRange(const MarketContext &fromMarketContext, datetime &fromStart, datetime &fromEnd, bool &fromLimited,
            M5ObservationUpdateTiming *fromTiming = NULL, const datetime fromSelectedBar = 0) {
        int first = 0;
        int last = 0;
        if (!readVisibleBars(fromMarketContext, first, last, fromTiming)) {
            return false;
        }

        // 休場日を枠数に含めず、表示足を丸ごと読み込める本数に絞る。
        int seconds = PeriodSeconds(fromMarketContext.timeFrame);
        if (seconds <= 0) {
            return false;
        }

        if (seconds > 300) {
            int capacity = M5_OBSERVATION_MAX_SLOTS / (seconds / 300);
            if (capacity <= 0) {
                return false;
            }

            int center = last;
            if (fromSelectedBar > 0) {
                center = iBarShift(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromSelectedBar, true);
                if (center < 0) {
                    return false;
                }

                first = MathMax(first, center);
                last = MathMin(last, center);
            }

            fromLimited = first - last + 1 > capacity;
            if (fromLimited) {
                last = MathMax(last, MathMin(center - capacity / 2, first - capacity + 1));
                first = last + capacity - 1;
            }
        }

        datetime oldest = 0;
        datetime newest = 0;
        if (!readVisibleBarTimes(fromMarketContext, first, last, oldest, newest, fromTiming)) {
            return false;
        }

        // M1でも可視範囲の両端を含むM5枠を読み込む。
        if (seconds <= 300) {
            return resolveM5Range(oldest, newest, fromStart, fromEnd, fromLimited, fromSelectedBar);
        }

        fromStart = oldest;
        fromEnd = newest + seconds;

        return fromSelectedBar == 0 || (fromSelectedBar >= fromStart && fromSelectedBar < fromEnd);
    }

    /**
     * 上位足では表示足の価格系列からM5枠を作る。始値テストでも下位足を参照しない。
     * 記録なしの枠も保持するが、既知時刻より後の枠は作らない。
     */
    static int copyDisplayBarTimes(const MarketContext &fromMarketContext, const datetime fromStart, const datetime fromEnd,
            const datetime fromKnownTime, datetime &fromTimes[], const bool fromOpeningsOnly = false) {
        if (fromMarketContext.timeFrame <= PERIOD_M5) {
            if (fromKnownTime < fromStart) {
                return -1;
            }

            datetime last = MathMin(fromEnd - 1, fromKnownTime);

            return CopyTime(fromMarketContext.symbolName, PERIOD_M5, fromStart, last, fromTimes);
        }

        int slots = PeriodSeconds(fromMarketContext.timeFrame) / 300;
        datetime bars[];
        int count = CopyTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromStart, fromEnd - 1, bars);
        if (slots <= 0 || count <= 0 || count > M5_OBSERVATION_MAX_SLOTS / slots) {
            return -1;
        }

        // 非表示の移動候補は実在する表示足の開始枠だけを作る。未記録でも選択位置は残す。
        if (fromOpeningsOnly) {
            slots = 1;
        }

        int slotCount = count * slots;
        if (ArrayResize(fromTimes, slotCount) != slotCount) {
            return -1;
        }

        int size = 0;
        for (int i = 0; i < count; i++) {
            for (int j = 0; j < slots; j++) {
                datetime barTime = bars[i] + j * 300;
                if (barTime < fromEnd && barTime <= fromKnownTime) {
                    fromTimes[size] = barTime;
                    size++;
                }
            }
        }

        ArrayResize(fromTimes, size);

        return size;
    }

private:
    /**
     * チャートの可視範囲を取得し、履歴の範囲内に収まる足の位置を返す。
     */
    static bool readVisibleBars(const MarketContext &fromMarketContext, int &fromFirst, int &fromLast,
            M5ObservationUpdateTiming *fromTiming) {
        if (fromTiming != NULL) {
            fromTiming.enter(observationSeries, GetMicrosecondCount());
        }

        int total = DrawChartViewCache::barCount(fromMarketContext.symbolName, fromMarketContext.timeFrame);
        if (fromTiming != NULL) {
            fromTiming.enter(observationChartRange, GetMicrosecondCount());
        }

        int first = (int)DrawChartViewCache::getInteger(0, CHART_FIRST_VISIBLE_BAR);
        if (fromTiming != NULL) {
            fromTiming.enter(observationVisibleBars, GetMicrosecondCount());
        }

        int visible = (int)DrawChartViewCache::getInteger(0, CHART_VISIBLE_BARS);
        if (fromTiming != NULL) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
        }

        if (total <= 0 || first < 0 || visible <= 0) {
            return false;
        }

        fromFirst = MathMin(first, total - 1);
        fromLast = MathMax(0, fromFirst - visible + 1);

        return true;
    }

    /**
     * 可視範囲の両端の時刻を取得し、履歴未取得や時刻逆転を除外する。
     */
    static bool readVisibleBarTimes(const MarketContext &fromMarketContext, const int fromFirst, const int fromLast,
            datetime &fromOldest, datetime &fromNewest, M5ObservationUpdateTiming *fromTiming) {
        if (fromTiming != NULL) {
            fromTiming.enter(observationSeries, GetMicrosecondCount());
        }

        fromOldest = DrawChartViewCache::barTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromFirst);
        fromNewest = DrawChartViewCache::barTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromLast);
        if (fromTiming != NULL) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
        }

        return fromOldest > 0 && fromNewest >= fromOldest;
    }

    /**
     * 表示足を含むM5枠の開始・終了時刻を求め、クリックしたM5枠を含む範囲に制限する。
     */
    static bool resolveM5Range(const datetime fromOldest, const datetime fromNewest,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited, const datetime fromSelectedBar) {
        fromStart = fromOldest / 300 * 300;
        fromEnd = fromNewest / 300 * 300 + 300;
        int span = M5_OBSERVATION_MAX_SLOTS * 300;
        fromLimited = fromEnd - fromStart > span;
        if (fromLimited) {
            datetime start = fromEnd - span;
            if (fromSelectedBar > 0) {
                datetime center = fromSelectedBar / 300 * 300;
                start = MathMax(fromStart, MathMin(start, center - span / 2));
            }

            fromStart = start;
            fromEnd = start + span;
        }

        return fromEnd > fromStart;
    }
};

#endif // MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH
