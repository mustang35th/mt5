//+------------------------------------------------------------------+
//|                                      M5ObservationNavigation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_NAVIGATION_MQH
#define MSTNG_M5_OBSERVATION_NAVIGATION_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\ElliotPanelCorrectionFilter.mqh>
#include <Mstng\Draw\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\MarkerHitIndex.mqh>

/**
 * 保存観測の前後移動先と移動間隔の説明を求める。
 * M5の描画済み目印とH1代表一覧を使い、ボタン表示と実際の移動で共用する。
 */
class M5ObservationNavigation {
public:
    /**
     * 前後の移動先を1回の走査で求める。移動先がなければ各出力を-1にする。
     * M1/M5は描画済み目印、H1は代表一覧を使い、未記録と同じH1足を除外する。
     * @param fromFilter 0は全件、-1は補正成功、正数はその時間足の補正成功。
     * @param fromPreviousIndex 古い側で最も近い観測の添字を返す。
     * @param fromNextIndex 新しい側で最も近い観測の添字を返す。
     */
    static void findAdjacent(const M5ObservationHistoryRecord &fromRecords[],
            const datetime fromTime, const ENUM_TIMEFRAMES fromPeriod,
            MarkerHitIndex &fromMarkers,
            H1ObservationRepresentativeCache &fromHours, int &fromPreviousIndex, int &fromNextIndex,
            const int fromFilter = 0) {
        fromPreviousIndex = -1;
        fromNextIndex = -1;
        if (fromTime <= 0) {
            return;
        }

        int count = fromMarkers.getCount();
        bool hourly = fromPeriod == PERIOD_H1;
        datetime comparisonTime = fromTime;
        if (hourly) {
            if (!fromHours.prepare(fromRecords)) {
                return;
            }

            count = fromHours.getCount();
            comparisonTime = fromTime / 3600 * 3600;
        }

        datetime previousTime = 0;
        datetime nextTime = 0;
        for (int i = 0; i < count; i++) {
            int recordIndex = i;
            if (hourly) {
                recordIndex = fromHours.getRecordIndex(i);
            } else {
                recordIndex = fromMarkers.getRecordIndex(i);
            }
            if (recordIndex < 0 || recordIndex >= ArraySize(fromRecords)) {
                continue;
            }
            if (fromRecords[recordIndex].id <= 0 || fromRecords[recordIndex].barTime <= 0) {
                continue;
            }
            if (!ElliotPanelCorrectionFilter::matches(fromFilter, fromRecords[recordIndex].correctionState,
                    fromRecords[recordIndex].correctionTimeFrame)) {
                continue;
            }

            datetime recordTime = fromRecords[recordIndex].barTime;
            if (hourly) {
                recordTime = recordTime / 3600 * 3600;
            }

            if (recordTime < comparisonTime) {
                if (fromPreviousIndex < 0 || recordTime > previousTime) {
                    fromPreviousIndex = recordIndex;
                    previousTime = recordTime;
                }
            } else if (recordTime > comparisonTime) {
                if (fromNextIndex < 0 || recordTime < nextTime) {
                    fromNextIndex = recordIndex;
                    nextTime = recordTime;
                }
            }
        }
    }

    /**
     * 前後の保存済み観測との間隔が5分を超える場合だけ、移動間隔を明示する。
     */
    static string gapText(const datetime fromTime, const datetime fromPreviousTime,
            const datetime fromNextTime) {
        string result = "";
        if (fromPreviousTime > 0 && fromTime - fromPreviousTime > 300) {
            result = "前まで " + IntegerToString((long)(fromTime - fromPreviousTime) / 60) + "分";
        }
        if (fromNextTime > 0 && fromNextTime - fromTime > 300) {
            if (result != "") {
                result += " / ";
            }

            result += "次まで " + IntegerToString((long)(fromNextTime - fromTime) / 60) + "分";
        }

        return result;
    }
};

#endif // MSTNG_M5_OBSERVATION_NAVIGATION_MQH
