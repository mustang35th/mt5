//+------------------------------------------------------------------+
//|                                   M5ObservationDisplayUpdate.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_DISPLAY_UPDATE_MQH
#define MSTNG_M5_OBSERVATION_DISPLAY_UPDATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordCounts.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>

/**
 * 保存観測の表示足を準備し、表示配列と件数を更新して失敗時の再取得範囲を判定する。
 * DB接続・表示の消去・読込状態の変更は呼出側が管理する。
 */
class M5ObservationDisplayUpdate {
public:
    /**
     * 再利用候補がある場合だけ先に表示足を取得し、既存の観測時刻と照合する。
     * 履歴不足は更新を中断し、時刻の不一致は取得済みの表示足を使って読み直す。
     */
    static bool prepareReuseRange(const MarketContext &fromMarketContext,
            const M5ObservationHistoryRecord &fromRecords[], M5ObservationRefresh &fromRefresh, datetime &fromBarTimes[]) {
        if (!fromRefresh.reuseRange.isAvailable()) {
            return true;
        }

        if (!prepareDisplayBarTimes(fromMarketContext, fromRefresh, fromBarTimes)) {
            return false;
        }

        if (!M5ObservationRecordUpdater::coversRange(fromRecords, fromBarTimes, fromRefresh.reuseRange)) {
            fromRefresh.reuseRange.clear();
        }

        return true;
    }

    /**
     * 表示足を取得する。履歴不足時は次のイベントで同じ範囲を再取得できるようにする。
     * H1ではH1系列から既知時刻までのM5枠を作り、始値テストで下位足を参照しない。
     */
    static bool prepareDisplayBarTimes(const MarketContext &fromMarketContext,
            const M5ObservationRefresh &fromRefresh, datetime &fromBarTimes[]) {
        int count = M5ObservationDisplayRange::copyDisplayBarTimes(fromMarketContext,
            fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime, fromBarTimes, fromRefresh.selectedBar > 0);

        return count > 0 && count <= M5_OBSERVATION_MAX_SLOTS;
    }

    /**
     * 読込済みの観測を表示足に合わせて反映する。差分で直接更新できた場合だけ変更範囲を絞る。
     * @param fromUpdateInPlace 同一の表示足配列へ差分を反映する場合true。
     * @return 更新結果。失敗時は呼出側で表示を復旧し、読込位置を確定しない。
     */
    static ENUM_M5_OBSERVATION_UPDATE_RESULT applyRecords(const long fromResolvedRunId,
            const M5ObservationRefresh &fromRefresh, const datetime &fromBarTimes[],
            const M5ObservationHistoryRecord &fromSaved[], M5ObservationHistoryRecord &fromRecords[],
            M5ObservationRecordCounts &fromCounts, bool &fromUpdateInPlace) {
        fromUpdateInPlace = canUpdateRecordsInPlace(fromResolvedRunId, fromRecords, fromRefresh, fromBarTimes);

        return M5ObservationRecordUpdater::update(fromRecords, fromBarTimes, fromSaved,
            fromRefresh.readStartTime, fromRefresh.startTime, fromRefresh.selectedRunId,
            fromUpdateInPlace, fromCounts, fromRefresh.reuseRange);
    }

    /**
     * 同じRunで表示足の並びが変わらない差分読込だけ、既存配列を直接更新できる。
     * 件数・両端が同じでも履歴補完で途中の足が変わった場合は再構築する。
     */
    static bool canUpdateRecordsInPlace(const long fromResolvedRunId,
            const M5ObservationHistoryRecord &fromRecords[], const M5ObservationRefresh &fromRefresh,
            const datetime &fromBarTimes[]) {
        return fromRefresh.readStartTime > fromRefresh.startTime && !fromRefresh.rangeInvalidated
            && fromResolvedRunId == fromRefresh.selectedRunId
            && M5ObservationRecordUpdater::hasSameRecordTimes(fromRecords, fromBarTimes);
    }

    /**
     * 配列更新に失敗した箇所を表示の待機理由に変換する。
     */
    static ENUM_M5_OBSERVATION_RECOVERY recoveryReason(const ENUM_M5_OBSERVATION_UPDATE_RESULT fromResult) {
        if (fromResult == M5_OBSERVATION_UPDATE_PREVIOUS_FAILED) {
            return M5_OBSERVATION_WAIT_PREVIOUS;
        }

        return M5_OBSERVATION_WAIT_DISPLAY;
    }

    /**
     * 表示範囲または表示足を確定できない場合だけ、次のイベントで範囲を再取得する。
     */
    static bool shouldResetRange(const ENUM_M5_OBSERVATION_RECOVERY fromReason) {
        return fromReason == M5_OBSERVATION_WAIT_CHART || fromReason == M5_OBSERVATION_WAIT_DISPLAY;
    }
};

#endif // MSTNG_M5_OBSERVATION_DISPLAY_UPDATE_MQH
