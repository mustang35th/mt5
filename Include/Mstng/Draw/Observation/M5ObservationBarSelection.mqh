//+------------------------------------------------------------------+
//|                                    M5ObservationBarSelection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_BAR_SELECTION_MQH
#define MSTNG_M5_OBSERVATION_BAR_SELECTION_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerTarget.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * メインチャートのクリック位置を保存観測の添字に変換する。
 * マーカーが未配置でも読込済みの足を選択できる。
 */
class M5ObservationBarSelection {
public:
    /**
     * サーバー時刻を足の開始時刻に合わせる。休日の空白や未来側は選択しない。
     */
    static datetime clickedBar(const ENUM_TIMEFRAMES fromPeriod, const int fromX, const int fromY) {
        if (!ZigZagElliotConfig::supportsM5ObservationDisplay(fromPeriod) || fromX < 0 || fromY < 0) {
            return 0;
        }

        int window = -1;
        datetime clicked = 0;
        double price = 0.0;
        if (!DrawSyncTiming::inverse(0, fromX, fromY, window, clicked, price) || window != 0 || clicked <= 0) {
            return 0;
        }

        int seconds = PeriodSeconds(fromPeriod);
        datetime bar = clicked / seconds * seconds;
        if (iBarShift(_Symbol, fromPeriod, bar, true) < 0) {
            return 0;
        }

        return bar;
    }

    /**
     * M1はその足を含むM5枠、M5以上は表示足の開始時刻に一致する枠を二分探索する。
     * 未記録を示す行も選択できるが、読込範囲外なら隣の足に移動しない。
     */
    static int findBar(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            const datetime fromBar, H1ObservationRepresentativeCache &fromHours) {
        if (fromBar <= 0) {
            return -1;
        }

        if (fromPeriod == PERIOD_M1) {
            int seconds = PeriodSeconds(PERIOD_M5);

            return M5ObservationRecordSearch::findRecordIndex(fromRecords, fromBar / seconds * seconds);
        }

        if (fromPeriod == PERIOD_M5) {
            return M5ObservationRecordSearch::findRecordIndex(fromRecords, fromBar);
        }

        if (fromPeriod <= PERIOD_M5 || !fromHours.prepare(fromRecords, PeriodSeconds(fromPeriod))) {
            return -1;
        }

        int first = 0;
        int last = fromHours.getCount();
        while (first < last) {
            int middle = first + (last - first) / 2;
            int index = fromHours.getRecordIndex(middle);
            if (index < 0 || index >= ArraySize(fromRecords)) {
                return -1;
            }

            datetime target = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[index].barTime);
            if (target == fromBar) {
                return index;
            }

            if (target < fromBar) {
                first = middle + 1;
            } else {
                last = middle;
            }
        }

        return -1;
    }
};

#endif // MSTNG_M5_OBSERVATION_BAR_SELECTION_MQH
