//+------------------------------------------------------------------+
//|                                      M5ObservationDataLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH

#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\M5ObservationReadData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>

/**
 * 表示側の接続を借りて保存M5観測と補正状態を取得する。
 * 取得結果の表示配列への反映と読込位置の確定は呼出側で行う。
 */
class M5ObservationDataLoader {
public:
    /**
     * DB更新番号を確認し、再利用できない場合だけ通常観測と対応する補正状態を読む。
     * 読込中のコミットを次回検出するため、取得前の更新番号を保持する。
     *
     * @return 既存配列を再利用できる場合と読込成功時はtrue。失敗時は接続を閉じる。
     */
    static bool read(const M5ObservationReadSource &fromSource, ZigZagElliotM5ObservationHistoryReader &fromReader,
            M5ObservationCorrectionMarkerReader &fromMarkers, M5ObservationReadState &fromState,
            M5ObservationUpdateTiming &fromTiming,
            M5ObservationRefresh &fromRefresh, M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        fromTiming.enter(observationDbOpen, GetMicrosecondCount());
        if (!fromState.getConnected()) {
            fromState.invalidate();
            fromState.setConnected(fromReader.open(fromSource.fileName,
                fromSource.useCommonFolder, fromError));
        }

        fromRefresh.dataVersion = fromReader.getDataVersion();
        fromTiming.enter(observationPrepare, GetMicrosecondCount());
        fromRefresh.reused = M5ObservationRefreshPolicy::canReuseObservations(fromState, fromRefresh);
        if (fromRefresh.reused) {
            fromTiming.setPath("cache");

            return true;
        }

        if (fromRefresh.dataVersion != fromState.getObservationDataVersion()) {
            fromRefresh.reuseRange.clear();
        }

        M5ObservationReadRequest request;
        prepareReadRequest(fromSource, fromState, fromRefresh, request);

        fromTiming.setPath("read-failed");
        fromTiming.enter(observationDatabase, GetMicrosecondCount());
        M5ObservationReadResult result = {};
        bool success = false;
        if (fromState.getConnected()) {
            success = fromReader.readRecords(request, result, fromSaved, fromError);
            fromTiming.setQueryTimes(fromReader.getRunMicroseconds(), fromReader.getSqlMicroseconds(),
                fromReader.getRestoreMicroseconds());
        }

        if (!success) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
            closeConnections(fromReader, fromMarkers, fromState);

            return false;
        }

        applyReadResult(result, fromSource, fromMarkers, fromTiming, fromRefresh, fromSaved);

        return true;
    }

    /**
     * 観測と補正の読取接続を閉じ、次回は更新番号を取得し直す。
     * 一時的な読込失敗でも使うため、設定Runや通貨強弱は変更しない。
     */
    static void closeConnections(ZigZagElliotM5ObservationHistoryReader &fromReader,
            M5ObservationCorrectionMarkerReader &fromMarkers, M5ObservationReadState &fromState) {
        fromReader.close();
        fromState.setConnected(false);
        fromMarkers.close();
    }

private:
    /**
     * 表示用の目印だけを取得する読込条件を組み立てる。
     * 最新Run追従を維持するため、設定Runと前回選択したRunを別々に渡す。
     */
    static void prepareReadRequest(const M5ObservationReadSource &fromSource, M5ObservationReadState &fromState,
            const M5ObservationRefresh &fromRefresh, M5ObservationReadRequest &fromRequest) {
        fromRequest.symbol = fromSource.symbol;
        fromRequest.mode = fromSource.mode;
        fromRequest.server = fromSource.server;
        fromRequest.requestedRunId = fromSource.runId;
        fromRequest.startTime = fromRefresh.startTime;
        fromRequest.endTime = fromRefresh.endTime;
        fromRequest.knownTime = fromRefresh.knownTime;

        fromRequest.cachedRunId = fromState.getResolvedRunId();
        fromRequest.incrementalStart = M5ObservationRefreshPolicy::resolveReadStart(fromState, fromRefresh);
        fromRequest.previousMaxId = fromState.getObservationMaxId();
        fromRequest.markersOnly = true;
        fromRequest.reuseRange = fromRefresh.reuseRange;
        fromRequest.reuseVersion = fromRefresh.dataVersion;
    }

    /**
     * DB読込に成功した回だけRun・読込位置・最大IDを反映する。
     * 範囲差分は統合後に全体を照合し、通常の全件・増分読込はここで取得分を照合する。
     */
    static void applyReadResult(const M5ObservationReadResult &fromResult, const M5ObservationReadSource &fromSource,
            M5ObservationCorrectionMarkerReader &fromMarkers, M5ObservationUpdateTiming &fromTiming,
            M5ObservationRefresh &fromRefresh, M5ObservationHistoryRecord &fromSaved[]) {
        fromRefresh.selectedRunId = fromResult.resolvedRunId;
        fromRefresh.readStartTime = fromResult.readStartTime;
        fromRefresh.maxId = fromResult.maxId;
        if (fromResult.reusedRange) {
            // 補正DBは独立して変化するため、既存分と統合した後で全表示足を照合する。
            fromTiming.setPath("range-delta");
            fromTiming.enter(observationRecords, GetMicrosecondCount());

            return;
        }

        fromRefresh.reuseRange.clear();
        M5ObservationCorrectionUpdater::apply(fromSource, fromRefresh, fromMarkers, fromSaved, fromTiming);
        fromTiming.enter(observationRecords, GetMicrosecondCount());
        fromTiming.setPath("full");
        if (fromRefresh.readStartTime > fromRefresh.startTime) {
            fromTiming.setPath("incremental");
        }

    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
