//+------------------------------------------------------------------+
//|                                    M5ObservationDisplayRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH
#define MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationUpdateTiming.mqh>

/**
 * 保存観測の可視範囲と表示用M5枠を計算する。
 * H1の時間境界・表示件数制限・既知時刻による未来枠除外を一か所で管理する。
 */
class M5ObservationDisplayRange {
public:
    /**
     * 可視チャート足の時刻をM5枠へ対応付け、最大2000枠に制限する。
     * H1は1時間を分断せず最大166時間（1992枠）に制限する。
     * @param fromTiming 任意の更新計測。価格系列とチャート情報の取得時間を分離する。
     */
    static bool getVisibleRange(const MarketContext &fromMarketContext, datetime &fromStart, datetime &fromEnd, bool &fromLimited,
            M5ObservationUpdateTiming *fromTiming = NULL) {
        if (fromTiming != NULL) {
            fromTiming.enter(observationSeries, GetMicrosecondCount());
        }

        int total = Bars(fromMarketContext.symbolName, fromMarketContext.timeFrame);
        if (fromTiming != NULL) {
            fromTiming.enter(observationChartRange, GetMicrosecondCount());
        }

        int first = (int)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR);
        int visible = (int)ChartGetInteger(0, CHART_VISIBLE_BARS);
        if (fromTiming != NULL) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
        }

        if (total <= 0 || first < 0 || visible <= 0) {
            return false;
        }

        first = MathMin(first, total - 1);
        int last = MathMax(0, first - visible + 1);
        if (fromTiming != NULL) {
            fromTiming.enter(observationSeries, GetMicrosecondCount());
        }

        datetime oldest = iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, first);
        datetime newest = iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, last);
        if (fromTiming != NULL) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
        }

        if (oldest <= 0 || newest < oldest) {
            return false;
        }

        fromStart = (datetime)(((long)oldest / 300) * 300);
        fromEnd = (datetime)(((long)newest / 300) * 300 + 300);
        if (fromMarketContext.timeFrame == PERIOD_H1) {
            fromStart = oldest;
            fromEnd = newest + 3600;
            fromLimited = fromEnd - fromStart > 166 * 3600;
            if (fromLimited) {
                fromStart = fromEnd - 166 * 3600;
            }

            return fromEnd > fromStart;
        }

        fromLimited = fromEnd - fromStart > 2000 * 300;
        if (fromLimited) {
            fromStart = fromEnd - 2000 * 300;
        }

        return fromEnd > fromStart;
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
        if (count <= 0 || count > 166 || ArrayResize(fromTimes, count * 12) != count * 12) {
            return -1;
        }

        int size = 0;
        for (int i = 0; i < count; i++) {
            for (int j = 0; j < 12; j++) {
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
};

#endif // MSTNG_M5_OBSERVATION_DISPLAY_RANGE_MQH
