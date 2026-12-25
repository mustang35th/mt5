//+------------------------------------------------------------------+
//|                                  H1ObservationRepresentative.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH
#define MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * H1表示の補正照合・描画・前後移動で同じM5記録を選択する。
 */
class H1ObservationRepresentative {
public:
    /**
     * H1枠の先頭で、最後に取得した保存観測を選ぶ。
     * 取得時刻が同じ場合はIDが大きい記録、全枠未記録なら先頭枠を選ぶ。
     * 取得時刻が未記録の場合はM5足時刻を使う。
     */
    static int hourRepresentativeIndex(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= ArraySize(fromRecords)) {
            return -1;
        }

        datetime hour = fromRecords[fromIndex].barTime / 3600 * 3600;
        if (fromIndex > 0 && fromRecords[fromIndex - 1].barTime / 3600 * 3600 == hour) {
            return -1;
        }

        int selected = fromIndex;
        datetime selectedTime = 0;
        for (int i = fromIndex; i < ArraySize(fromRecords); i++) {
            if (fromRecords[i].barTime / 3600 * 3600 != hour) {
                break;
            }
            if (fromRecords[i].id <= 0) {
                continue;
            }

            datetime captureTime = fromRecords[i].captureTime;
            if (captureTime <= 0) {
                captureTime = fromRecords[i].barTime;
            }
            if (fromRecords[selected].id <= 0 || captureTime > selectedTime
                    || (captureTime == selectedTime && fromRecords[i].id > fromRecords[selected].id)) {
                selected = i;
                selectedTime = captureTime;
            }
        }

        return selected;
    }
};

#endif // MSTNG_H1_OBSERVATION_REPRESENTATIVE_MQH
