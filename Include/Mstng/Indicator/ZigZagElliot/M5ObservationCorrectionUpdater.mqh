//+------------------------------------------------------------------+
//|                               M5ObservationCorrectionUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH

#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationUpdateTiming.mqh>

/**
 * 保存M5観測の取得方法に応じて補正DBの照合範囲と既存結果の再利用可否を決定する。
 */
class M5ObservationCorrectionUpdater {
public:
    /**
     * 新規取得分は読込開始以降、再利用中の配列と範囲統合後の配列は表示範囲全体を照合する。
     * 既存結果を保持できるのは配列自体を変更していない定期確認時だけ。
     */
    static void apply(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            M5ObservationCorrectionMarkerReader &fromMarkers, M5ObservationHistoryRecord &fromRecords[],
            M5ObservationUpdateTiming &fromTiming) {
        datetime startTime = fromRefresh.readStartTime;
        if (fromRefresh.reused || fromRefresh.reuseRange.isAvailable()) {
            startTime = fromRefresh.startTime;
        }

        fromTiming.enter(observationDbCorrection, GetMicrosecondCount());
        fromMarkers.apply(fromRecords, fromSource.correctionFile, fromSource.fileName,
            fromSource.useCommonFolder, fromSource.mode, fromSource.symbol, startTime, fromRefresh.endTime,
            fromRefresh.reused);
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH
