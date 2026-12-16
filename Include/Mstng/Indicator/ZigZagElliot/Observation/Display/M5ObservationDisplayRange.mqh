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
 * H1の時間境界・表示件数制限・既知時刻による未来枠除外を一か所で管理する。
 */
class M5ObservationDisplayRange {
public:
    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。H1は1時間を分断しない。
     * @param fromTiming 任意の更新計測。価格系列とチャート情報の取得時間を分離する。
     */
    static bool getVisibleRange(const MarketContext &fromMarketContext, datetime &fromStart, datetime &fromEnd, bool &fromLimited,
            M5ObservationUpdateTiming *fromTiming = NULL) {
        int first = 0;
        int last = 0;
        if (!readVisibleBars(fromMarketContext, first, last, fromTiming)) {
            return false;
        }

        datetime oldest = 0;
        datetime newest = 0;
        if (!readVisibleBarTimes(fromMarketContext, first, last, oldest, newest, fromTiming)) {
            return false;
        }

        if (fromMarketContext.timeFrame == PERIOD_H1) {
            return resolveH1Range(oldest, newest, fromStart, fromEnd, fromLimited);
        }

        return resolveM5Range(oldest, newest, fromStart, fromEnd, fromLimited);
    }

    /**
     * H1ではH1価格系列からM5枠を作る。始値テストでも下位足を参照しない。
     * 記録なしの枠も保持するが、既知時刻より後の枠は作らない。
     */
    static int copyDisplayBarTimes(const MarketContext &fromMarketContext, const datetime fromStart, const datetime fromEnd,
            const datetime fromKnownTime, datetime &fromTimes[]) {
        if (fromMarketContext.timeFrame != PERIOD_H1) {
            return CopyTime(fromMarketContext.symbolName, PERIOD_M5, fromStart, fromEnd - 1, fromTimes);
        }

        datetime hours[];
        int count = CopyTime(fromMarketContext.symbolName, PERIOD_H1, fromStart, fromEnd - 1, hours);
        if (count <= 0 || count > M5_OBSERVATION_MAX_HOURS) {
            return -1;
        }

        int slotCount = count * M5_OBSERVATION_SLOTS_PER_HOUR;
        if (ArrayResize(fromTimes, slotCount) != slotCount) {
            return -1;
        }

        int size = 0;
        for (int i = 0; i < count; i++) {
            for (int j = 0; j < M5_OBSERVATION_SLOTS_PER_HOUR; j++) {
                datetime barTime = hours[i] + j * 300;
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
     * 表示足を含むM5枠の開始・終了時刻を求め、直近の最大枠数に制限する。
     */
    static bool resolveM5Range(const datetime fromOldest, const datetime fromNewest,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        fromStart = (datetime)(((long)fromOldest / 300) * 300);
        fromEnd = (datetime)(((long)fromNewest / 300) * 300 + 300);
        fromLimited = fromEnd - fromStart > M5_OBSERVATION_MAX_SLOTS * 300;
        if (fromLimited) {
            fromStart = fromEnd - M5_OBSERVATION_MAX_SLOTS * 300;
        }

        return fromEnd > fromStart;
    }

    /**
     * H1の各足を分断せず、上限内に収まる時間数だけを残す。
     */
    static bool resolveH1Range(const datetime fromOldest, const datetime fromNewest,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        fromStart = fromOldest;
        fromEnd = fromNewest + 3600;
        fromLimited = fromEnd - fromStart > M5_OBSERVATION_MAX_HOURS * 3600;
        if (fromLimited) {
            fromStart = fromEnd - M5_OBSERVATION_MAX_HOURS * 3600;
        }

        return fromEnd > fromStart;
    }
};

#endif // MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH
