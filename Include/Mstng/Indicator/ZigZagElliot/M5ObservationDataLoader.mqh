//+------------------------------------------------------------------+
//|                                      M5ObservationDataLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH

#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationUpdateTiming.mqh>

/**
 * 1回の観測読込に使用する参照先。設定Runと前回解決したRunを区別する。
 */
struct M5ObservationReadSource {
    /** 対象銘柄。 */
    string symbol;

    /** LIVEまたはTESTER。 */
    string mode;

    /** 参照サーバー。 */
    string server;

    /** 設定Run。0は最新の対象Runに追従する。 */
    long runId;

    /** 観測DBのファイル名。 */
    string fileName;

    /** 共通フォルダーを参照する場合true。 */
    bool useCommonFolder;

    /** 同じモードの補正DBのファイル名。 */
    string correctionFile;
};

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

        datetime incrementalStart = M5ObservationRefreshPolicy::resolveReadStart(fromState, fromRefresh);
        if (fromRefresh.dataVersion != fromState.getObservationDataVersion()) {
            fromRefresh.reuseStart = 0;
            fromRefresh.reuseEnd = 0;
        }

        fromRefresh.selectedRunId = fromState.getResolvedRunId();
        fromTiming.setPath("read-failed");
        fromTiming.enter(observationDatabase, GetMicrosecondCount());
        bool success = false;
        if (fromState.getConnected()) {
            success = fromReader.selectRecords(fromSource.symbol,
                fromSource.mode, fromSource.server, fromSource.runId,
                fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
                fromRefresh.selectedRunId, fromSaved, fromError,
                fromState.getResolvedRunId(), incrementalStart, fromState.getObservationMaxId(), true,
                fromRefresh.reuseStart, fromRefresh.reuseEnd, fromRefresh.dataVersion);
            fromTiming.setQueryTimes(fromReader.getRunMicroseconds(), fromReader.getSqlMicroseconds(),
                fromReader.getRestoreMicroseconds());
        }

        if (!success) {
            fromTiming.enter(observationPrepare, GetMicrosecondCount());
            fromReader.close();
            fromState.setConnected(false);

            return false;
        }

        fromRefresh.readStartTime = fromReader.getLastReadStartTime();
        fromRefresh.maxId = fromReader.getLastReadMaxId();
        if (fromReader.hasReusedRange()) {
            // 補正DBは独立して変化するため、既存分と統合した後で全表示足を照合する。
            fromTiming.setPath("range-delta");
            fromTiming.enter(observationRecords, GetMicrosecondCount());

            return true;
        }

        fromRefresh.reuseStart = 0;
        fromRefresh.reuseEnd = 0;
        fromTiming.enter(observationDbCorrection, GetMicrosecondCount());
        fromMarkers.apply(fromSaved, fromSource.correctionFile,
            fromSource.fileName, fromSource.useCommonFolder,
            fromSource.mode, fromSource.symbol, fromRefresh.readStartTime, fromRefresh.endTime, false);
        fromTiming.enter(observationRecords, GetMicrosecondCount());
        fromTiming.setPath("full");
        if (fromRefresh.readStartTime > fromRefresh.startTime) {
            fromTiming.setPath("incremental");
        }

        return true;
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DATA_LOADER_MQH
