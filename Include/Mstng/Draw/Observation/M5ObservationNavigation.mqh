//+------------------------------------------------------------------+
//|                                      M5ObservationNavigation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_NAVIGATION_MQH
#define MSTNG_M5_OBSERVATION_NAVIGATION_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarTarget.mqh>
#include <Mstng\Draw\Panel\ElliotPanelCorrectionFilter.mqh>
#include <Mstng\Util\TimeUtil.mqh>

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
 * 時刻昇順の観測一覧を使い、ボタン表示と実際の移動で共用する。
 */
class M5ObservationNavigation {
public:
    /**
     * 同じ時間足と補正条件で移動先とパネルの案内をまとめて求める。
     */
    static void preparePanel(const M5ObservationSummary &fromRecords[],
            const datetime fromTime, const ENUM_TIMEFRAMES fromPeriod,
            const int fromFilter, M5ObservationNavigationResult &fromResult,
            const int fromSelectedIndex = -1) {
        findAdjacent(fromRecords, fromTime, fromPeriod,
            fromResult.previousIndex, fromResult.nextIndex, fromFilter, fromSelectedIndex);
        fromResult.canPrevious = fromResult.previousIndex >= 0;
        fromResult.canNext = fromResult.nextIndex >= 0;
        if (fromFilter != 0 && !fromResult.canPrevious && !fromResult.canNext) {
            fromResult.hint = "前後に該当する補正なし / 条件を変更するか表示範囲を広げてください";

            return;
        }

        datetime previousTime = 0;
        datetime nextTime = 0;
        if (fromResult.canPrevious) {
            previousTime = M5ObservationBarTarget::targetTime(fromPeriod, fromRecords[fromResult.previousIndex].barTime);
        }
        if (fromResult.canNext) {
            nextTime = M5ObservationBarTarget::targetTime(fromPeriod, fromRecords[fromResult.nextIndex].barTime);
        }

        datetime comparisonTime = M5ObservationBarTarget::targetTime(fromPeriod, fromTime);
        if (fromPeriod > PERIOD_M5) {
            fromResult.hint = "前・次：" + TimeUtil::convertTimeFrameToString(fromPeriod) + "足単位（読込範囲内） / 行選択で詳細";
            string barGap = gapText(comparisonTime, previousTime, nextTime);
            if (barGap != "") {
                fromResult.hint += " / " + barGap;
            }

            return;
        }

        fromResult.hint = "前・次：読込範囲内 / 行選択で詳細 / M1は未収録";
        string gap = gapText(comparisonTime, previousTime, nextTime);
        if (gap != "") {
            fromResult.hint = gap + " / M1は未収録";
        }
    }

    /**
     * 時刻昇順の一覧を二分探索し、両側で最初に一致する移動先を求める。移動先がなければ各出力を-1にする。
     * 未記録と同じ表示足を除外する。
     * @param fromFilter 0は全件、-1は補正成功、正数はその時間足の補正成功。
     * @param fromPreviousIndex 古い側で最も近い観測の添字を返す。
     * @param fromNextIndex 新しい側で最も近い観測の添字を返す。
     */
    static void findAdjacent(const M5ObservationSummary &fromRecords[],
            const datetime fromTime, const ENUM_TIMEFRAMES fromPeriod,
            int &fromPreviousIndex, int &fromNextIndex,
            const int fromFilter = 0, const int fromSelectedIndex = -1) {
        fromPreviousIndex = -1;
        fromNextIndex = -1;
        if (fromTime <= 0) {
            return;
        }

        int count = ArraySize(fromRecords);
        datetime comparisonTime = M5ObservationBarTarget::targetTime(fromPeriod, fromTime);
        int first = M5ObservationRecordSearch::lowerBound(fromRecords, comparisonTime, fromSelectedIndex);

        int seconds = 0;
        if (fromPeriod > PERIOD_M5) {
            seconds = PeriodSeconds(fromPeriod);
        }

        for (int i = first - 1; i >= 0; i--) {
            if (matchesTarget(fromRecords[i], seconds, fromFilter)) {
                fromPreviousIndex = i;
                break;
            }
        }

        for (int i = first; i < count; i++) {
            if (fromRecords[i].barTime > comparisonTime && matchesTarget(fromRecords[i], seconds, fromFilter)) {
                fromNextIndex = i;
                break;
            }
        }
    }

    /**
     * 前後の保存済み観測との間隔が5分を超える場合だけ、移動間隔を明示する。
     */
    static string gapText(const datetime fromTime, const datetime fromPreviousTime,
            const datetime fromNextTime) {
        string result = "";
        if (fromPreviousTime > 0 && fromTime - fromPreviousTime > M5_BAR_SECONDS) {
            result = "前まで " + IntegerToString((long)(fromTime - fromPreviousTime) / 60) + "分";
        }
        if (fromNextTime > 0 && fromNextTime - fromTime > M5_BAR_SECONDS) {
            if (result != "") {
                result += " / ";
            }

            result += "次まで " + IntegerToString((long)(fromNextTime - fromTime) / 60) + "分";
        }

        return result;
    }

private:
    /**
     * 未記録と上位足の途中の観測を除き、補正フィルターを適用する。
     */
    static bool matchesTarget(const M5ObservationSummary &fromRecord, const int fromSeconds, const int fromFilter) {
        return fromRecord.id > 0 && fromRecord.barTime > 0
            && (fromSeconds == 0 || fromRecord.barTime % fromSeconds == 0)
            && ElliotPanelCorrectionFilter::matches(fromFilter, fromRecord.correctionState, fromRecord.correctionTimeFrame);
    }
};

#endif // MSTNG_M5_OBSERVATION_NAVIGATION_MQH
