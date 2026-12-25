//+------------------------------------------------------------------+
//|                                      M5ObservationNavigation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_NAVIGATION_MQH
#define MSTNG_M5_OBSERVATION_NAVIGATION_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerTarget.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Panel\ElliotPanelCorrectionFilter.mqh>

/**
 * 保存観測の移動先とパネルに表示する操作案内。
 */
struct M5ObservationNavigationResult {
    /** 古い側の観測添字。対象なしは-1。 */
    int previousIndex;

    /** 新しい側の観測添字。対象なしは-1。 */
    int nextIndex;

    /** 前の観測へ移動できるか。 */
    bool canPrevious;

    /** 次の観測へ移動できるか。 */
    bool canNext;

    /** 移動間隔や補正条件の案内。 */
    string hint;
};

/**
 * 保存観測の前後移動先と移動間隔の説明を求める。
 * M5の描画済み目印とH1代表一覧を使い、ボタン表示と実際の移動で共用する。
 */
class M5ObservationNavigation {
public:
    /**
     * 同じ時間足と補正条件で移動先とパネルの案内をまとめて求める。
     */
    static void preparePanel(const M5ObservationHistoryRecord &fromRecords[],
            const datetime fromTime, const ENUM_TIMEFRAMES fromPeriod,
            MarkerHitIndex &fromMarkers, H1ObservationRepresentativeCache &fromHours,
            const int fromFilter, M5ObservationNavigationResult &fromResult) {
        findAdjacent(fromRecords, fromTime, fromPeriod, fromMarkers, fromHours,
            fromResult.previousIndex, fromResult.nextIndex, fromFilter);
        fromResult.canPrevious = fromResult.previousIndex >= 0;
        fromResult.canNext = fromResult.nextIndex >= 0;
        if (fromFilter != 0 && !fromResult.canPrevious && !fromResult.canNext) {
            fromResult.hint = "前後に該当する補正なし / 条件を変更するか表示範囲を広げてください";

            return;
        }

        datetime previousTime = 0;
        datetime nextTime = 0;
        if (fromResult.canPrevious) {
            previousTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[fromResult.previousIndex].barTime);
        }
        if (fromResult.canNext) {
            nextTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[fromResult.nextIndex].barTime);
        }

        datetime comparisonTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromTime);
        if (fromPeriod == PERIOD_H1) {
            fromResult.hint = "前・次：H1足単位（読込範囲内） / 行選択で詳細";
            string hourlyGap = gapText(comparisonTime, previousTime, nextTime);
            if (hourlyGap != "") {
                fromResult.hint += " / " + hourlyGap;
            }

            return;
        }

        fromResult.hint = "前・次：表示範囲内 / 行選択で詳細 / M1は未収録";
        string gap = gapText(comparisonTime, previousTime, nextTime);
        if (gap != "") {
            fromResult.hint = gap + " / M1は未収録";
        }
    }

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
        datetime comparisonTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromTime);
        if (hourly) {
            if (!fromHours.prepare(fromRecords)) {
                return;
            }

            count = fromHours.getCount();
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

            datetime recordTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[recordIndex].barTime);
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
