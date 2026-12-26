//+------------------------------------------------------------------+
//|                                      M5ObservationDataLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionSummaryReader.mqh>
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
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationReadState &fromState,
            M5ObservationUpdateTiming &fromTiming,
            M5ObservationRefresh &fromRefresh, M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        fromTiming.enter(observationDbOpen, GetMicrosecondCount());
        ensureConnection(fromSource, fromReader, fromState, fromError);
        fromRefresh.dataVersion = fromReader.getDataVersion();
        fromTiming.enter(observationPrepare, GetMicrosecondCount());

        if (checkCacheReuse(fromState, fromRefresh)) {
            fromTiming.setPath(M5_OBSERVATION_PATH_CACHE);

            return true;
        }

        M5ObservationReadRequest request;
        prepareReadRequest(fromSource, fromState, fromRefresh, request);

        fromTiming.setPath(M5_OBSERVATION_PATH_READ_FAILED);
        fromTiming.enter(observationDatabase, GetMicrosecondCount());
        M5ObservationReadResult result = {};
        if (!fromState.getConnected() || !readRecords(fromReader, fromTiming, request, result, fromSaved, fromError)) {
            handleReadFailure(fromReader, fromSummaries, fromState, fromTiming);

            return false;
        }

        bool versionChanged = fromRefresh.dataVersion > 0 && fromState.getObservationDataVersion() > 0
            && fromRefresh.dataVersion != fromState.getObservationDataVersion();
        DrawWorkload::recordQuery(fromReader.getSqlRows(), fromReader.getSqlMicroseconds(), versionChanged, result.symbolUnchanged);
        if (result.symbolUnchanged) {
            fromState.acceptSymbolVersion(fromRefresh.dataVersion, result.maxId);
            fromRefresh.reused = true;
            fromTiming.setPath(M5_OBSERVATION_PATH_CACHE);

            return true;
        }


        if (!result.reusedRange && result.readStartTime == fromRefresh.startTime) {
            fromTiming.setFullReason(fromState.fullReadReason(fromRefresh.dataVersion, result.resolvedRunId, result.maxId,
                fromRefresh.reuseRange.isAvailable() || fromRefresh.incrementalStart > 0, fromRefresh.rangeInvalidated));
        }

        applyReadResult(result, fromSource, fromSummaries, fromTiming, fromRefresh, fromSaved);

        return true;
    }

    /**
     * 観測と補正の読取接続を閉じ、次回は更新番号を取得し直す。
     * 一時的な読込失敗でも使うため、設定Runや通貨強弱は変更しない。
     */
    static void closeConnections(ZigZagElliotM5ObservationHistoryReader &fromReader,
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationReadState &fromState) {
        fromReader.close();
        fromState.setConnected(false);
        fromSummaries.close();
    }

private:
    /**
     * 初回・再接続時だけ以前の差分情報を破棄して接続を試みる。
     */
    static void ensureConnection(const M5ObservationReadSource &fromSource, ZigZagElliotM5ObservationHistoryReader &fromReader,
            M5ObservationReadState &fromState, string &fromError) {
        if (!fromState.getConnected()) {
            fromState.invalidate();
            fromState.setConnected(fromReader.open(fromSource.fileName,
                fromSource.useCommonFolder, fromError));
        }
    }

    /**
     * 既存配列の再利用可否を記録し、DB更新時はスクロール用の再利用範囲も解除する。
     */
    static bool checkCacheReuse(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh) {
        fromRefresh.reused = M5ObservationRefreshPolicy::canReuseObservations(fromState, fromRefresh);
        if (!fromRefresh.reused && fromRefresh.dataVersion != fromState.getObservationDataVersion()) {
            fromRefresh.reuseRange.clear();
        }

        return fromRefresh.reused;
    }

    /**
     * 一覧用の観測情報だけを取得する読込条件を組み立てる。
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
        fromRequest.allowLiveH1Read = fromRefresh.h1Display && fromSource.mode == "LIVE" && !Util::isStrategyTester();
        long previousVersion = fromState.getObservationDataVersion();
        fromRequest.compareSymbol = fromRequest.allowLiveH1Read && fromRefresh.dataVersion > 0
            && fromRefresh.dataVersion != previousVersion && !fromRefresh.rangeInvalidated && !fromRefresh.barChanged
            && !fromRefresh.clockRewound && fromState.canReuseObservations(fromRefresh.nowTick, previousVersion, false, false);
        fromRequest.reuseRange = fromRefresh.reuseRange;
        fromRequest.reuseVersion = fromRefresh.dataVersion;
    }

    /**
     * 接続済みの観測DBから取得し、成否を問わず実行したクエリの時間を記録する。
     */
    static bool readRecords(ZigZagElliotM5ObservationHistoryReader &fromReader, M5ObservationUpdateTiming &fromTiming,
            const M5ObservationReadRequest &fromRequest, M5ObservationReadResult &fromResult,
            M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        bool success = fromReader.readRecords(fromRequest, fromResult, fromSaved, fromError);
        fromTiming.setQueryTimes(fromReader.getRunMicroseconds(), fromReader.getSqlMicroseconds(),
            fromReader.getRestoreMicroseconds());

        return success;
    }

    /**
     * 失敗時はDB計測を終了してから観測と補正の接続を解放する。
     */
    static void handleReadFailure(ZigZagElliotM5ObservationHistoryReader &fromReader,
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationReadState &fromState,
            M5ObservationUpdateTiming &fromTiming) {
        fromTiming.enter(observationPrepare, GetMicrosecondCount());
        closeConnections(fromReader, fromSummaries, fromState);
    }

    /**
     * DB読込に成功した回だけRun・読込位置・最大IDを反映する。
     * 範囲差分は統合後に全体を照合し、通常の全件・増分読込はここで取得分を照合する。
     */
    static void applyReadResult(const M5ObservationReadResult &fromResult, const M5ObservationReadSource &fromSource,
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationUpdateTiming &fromTiming,
            M5ObservationRefresh &fromRefresh, M5ObservationHistoryRecord &fromSaved[]) {
        fromRefresh.selectedRunId = fromResult.resolvedRunId;
        fromRefresh.readStartTime = fromResult.readStartTime;
        fromRefresh.maxId = fromResult.maxId;

        if (!fromResult.reusedRange) {
            fromRefresh.reuseRange.clear();
        }

        M5ObservationCorrectionUpdater::apply(fromSource, fromRefresh, fromSummaries, fromSaved, fromTiming);
        if (fromResult.reusedRange) {
            fromTiming.setPath(M5_OBSERVATION_PATH_RANGE_DELTA);
            fromTiming.enter(observationRecords, GetMicrosecondCount());

            return;
        }

        fromTiming.enter(observationRecords, GetMicrosecondCount());
        fromTiming.setPath(M5_OBSERVATION_PATH_FULL);
        if (fromRefresh.readStartTime > fromRefresh.startTime) {
            fromTiming.setPath(M5_OBSERVATION_PATH_INCREMENTAL);
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
