//+------------------------------------------------------------------+
//|                            M5ObservationCorrectionCacheState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_CACHE_STATE_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_CACHE_STATE_MQH

#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>

/**
 * 選択中のM5観測の識別情報と、補正DBを再照会する時刻を管理する。
 * 比較データとDB接続は保持しない。
 */
class M5ObservationCorrectionCacheState {
public:
    /**
     * 明示的に再選択した場合は同じ観測でも照会を許可する。
     */
    void invalidate() {
        this.observationId = -1;
        this.runId = 0;
        this.snapshotHash = "";
        this.runUid = "";
        this.correctionState = "";
        this.correctionTimeFrame = PERIOD_CURRENT;
        this.loadedTick = 0;
        this.symbolName = "";
        this.barTime = 0;
    }

    /**
     * 元観測の識別情報と補正状態が前回の選択と一致するか確認する。
     */
    bool matches(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol) {
        return M5ObservationIdentity::matches(fromRecord, this.runId, this.runUid,
                this.observationId, this.snapshotHash)
            && this.barTime == fromRecord.barTime && this.correctionState == fromRecord.correctionState
            && this.correctionTimeFrame == fromRecord.correctionTimeFrame && this.symbolName == fromSymbol;
    }

    /**
     * 同じ観測でも前回の試行から60秒経過したら再確認する。
     */
    bool isExpired(const ulong fromNowTick) {
        return fromNowTick - this.loadedTick >= M5_OBSERVATION_CORRECTION_CHECK_MS;
    }

    /**
     * 未収録・照合待ち・読込失敗でも連続照会を避けるため、試行開始時に記録する。
     */
    void beginAttempt(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol, const ulong fromNowTick) {
        this.observationId = fromRecord.id;
        this.runId = fromRecord.runId;
        this.snapshotHash = fromRecord.snapshotHash;
        this.runUid = fromRecord.runUid;
        this.correctionState = fromRecord.correctionState;
        this.correctionTimeFrame = fromRecord.correctionTimeFrame;
        this.loadedTick = fromNowTick;
        this.symbolName = fromSymbol;
        this.barTime = fromRecord.barTime;
    }

private:
    /** 前回の選択銘柄。 */
    string symbolName;

    /** 前回の選択足の開始時刻。 */
    datetime barTime;

    /** 前回読込の元観測ID。 */
    long observationId;

    /** 前回読込の元Run ID。 */
    long runId;

    /** 表示キャッシュと補正保存を照合するハッシュ。 */
    string snapshotHash;

    /** 過去Runによる補完を含めた元観測のRun UID。 */
    string runUid;

    /** 遅れて補正が保存された時に選択中の比較も更新する。 */
    string correctionState;

    /** 補正状態が同じでも対象時間足が変われば再取得する。 */
    int correctionTimeFrame;

    /** 同じ選択を確認した端末稼働時間。 */
    ulong loadedTick;
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_CACHE_STATE_MQH
