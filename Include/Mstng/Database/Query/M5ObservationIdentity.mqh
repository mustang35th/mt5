//+------------------------------------------------------------------+
//|                                        M5ObservationIdentity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_IDENTITY_MQH
#define MSTNG_M5_OBSERVATION_IDENTITY_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 保存M5観測の補正状態と選択パネルで元観測の識別条件を共有する。
 */
class M5ObservationIdentity {
public:
    /**
     * 未収録・照合待ちを含め、同じ選択をキャッシュできるか識別情報を比較する。
     * 時刻・銘柄・補正状態は呼び出し側で別途確認する。
     */
    static bool matches(const M5ObservationSummary &fromRecord, const long fromRunId,
            const string fromRunUid, const long fromId, const string fromHash) {
        return fromRecord.runId == fromRunId && fromRecord.runUid == fromRunUid
            && fromRecord.id == fromId && fromRecord.snapshotHash == fromHash;
    }

    /**
     * 空の識別情報同士を補正DBの一致として扱わない。
     */
    static bool hasCorrectionKey(const M5ObservationSummary &fromRecord) {
        return fromRecord.runUid != "" && fromRecord.snapshotHash != "";
    }
};

#endif // MSTNG_M5_OBSERVATION_IDENTITY_MQH
