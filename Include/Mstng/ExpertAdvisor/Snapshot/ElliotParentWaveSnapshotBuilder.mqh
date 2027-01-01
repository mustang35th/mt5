//+------------------------------------------------------------------+
//|                              ElliotParentWaveSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_WAVE_SNAPSHOT_BUILDER_MQH
#define MSTNG_ELLIOT_PARENT_WAVE_SNAPSHOT_BUILDER_MQH

#include <Mstng\Elliot\Parent\ElliotParentWaveCalculator.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWavePolicy.mqh>

/**
 * アラートと観測の時間足別データに、保存時点の親波情報を設定する。
 */
class ElliotParentWaveSnapshotBuilder {
public:
    /**
     * 副次波なしと親波取得不可を区別し、第1波では値幅だけを保存する。
     * @param fromEntity 今回の保存用に初期化した時間足別データ
     */
    template<typename TimeFrameEntity>
    static void fillParentWave(Wave *fromWave, ZigZagPoint *fromPoint,
            TimeFrameEntity &fromEntity, const bool fromAllowAddedEnd = false) {
        fromEntity.parentInfoStatus = "NOT_APPLICABLE";
        fromEntity.parentRatioStatus = "NOT_APPLICABLE";
        if (StringLen(fromPoint.subElliotLabel) == 0) {
            return;
        }

        fromEntity.parentInfoStatus = "UNAVAILABLE";
        fromEntity.parentRatioStatus = "UNAVAILABLE";
        ElliotParentWaveData parent;
        ElliotParentWaveCalculator::fill(fromWave, parent);
        if (!parent.hasParentWave && fromAllowAddedEnd && fromPoint.isAddedPoint && fromWave != NULL) {
            ElliotParentWaveCalculator::fillAt(fromWave, fromWave.zigZagPointList.Total() - 1, parent, true);
        }

        if (!parent.hasParentWave) {
            return;
        }

        fromEntity.parentInfoStatus = "AVAILABLE";
        fromEntity.parentWaveIndex = parent.parentWaveIndex;
        fromEntity.parentWaveLabel = parent.parentWaveLabel;
        fromEntity.parentIsUptrend = parent.parentIsUptrend;
        fromEntity.parentPipsDiff = parent.parentPipsDiff;
        fromEntity.parentRatio = parent.parentRatio;
        fromEntity.parentStartTime = parent.parentStartTime;
        fromEntity.parentEndTime = parent.parentEndTime;
        fromEntity.parentStartRate = parent.parentStartRate;
        fromEntity.parentEndRate = parent.parentEndRate;

        fromEntity.parentRatioType = ElliotParentWavePolicy::ratioType(parent.parentWaveIndex);
        if (fromEntity.parentRatioType == "") {
            fromEntity.parentRatioStatus = "NOT_APPLICABLE";

            return;
        }

        if (parent.hasParentRatio) {
            fromEntity.parentRatioStatus = "AVAILABLE";
        }
    }
};

#endif // MSTNG_ELLIOT_PARENT_WAVE_SNAPSHOT_BUILDER_MQH
