//+------------------------------------------------------------------+
//|                                     EaH1RangeSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_H1_RANGE_SNAPSHOT_BUILDER_MQH
#define MSTNG_EA_H1_RANGE_SNAPSHOT_BUILDER_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWaveCalculator.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * H1の判定値と親波・副次波を判定時点の状態で記録する。
 */
class EaH1RangeSnapshotBuilder {
public:
    /**
     * 採用分析のH1親区間と最新副次波を分け、実際に比較した閾値を判定時のまま保存する。
     * 初回シグナル未成立時は統計を再取得せず、波動情報だけを残す。
     */
    static void appendH1Snapshot(string &fromText, Elliot *fromH1, const bool fromEvaluated,
            const H1RangeWarning &fromRange) {
        string status = "NOT_EVALUATED";
        if (fromEvaluated) {
            status = "OFF";
            if (fromRange.enabled) {
                status = fromRange.status;
            }
        }

        EaTextUtil::appendField(fromText, "H1_RANGE_STATUS", status);
        if (fromEvaluated && fromRange.enabled) {
            string threshold = "UNAVAILABLE";
            if (fromRange.threshold > 0.0 && fromRange.sampleCount > 0) {
                threshold = EaTextUtil::snapshotNumber(fromRange.threshold);
            }

            EaTextUtil::appendField(fromText, "H1_RANGE_THRESHOLD_PIPS", threshold);
            EaTextUtil::appendField(fromText, "H1_RANGE_SAMPLE_COUNT", IntegerToString(fromRange.sampleCount));
            EaTextUtil::appendField(fromText, "H1_RANGE_STATISTICS_PERIOD", fromRange.statisticsPeriod);
        }

        ZigZagPoint *latest = fromH1.getLatestPoint();
        EaTextUtil::appendField(fromText, "H1_PARENT_INDEX", IntegerToString(latest.elliotIndex));
        EaTextUtil::appendField(fromText, "H1_PARENT_LABEL", latest.elliotLabel);
        string parentPips = "UNAVAILABLE";
        int direction = 0;
        if (fromRange.hasPips && fromRange.parentWaveIndex == latest.elliotIndex) {
            parentPips = EaTextUtil::snapshotNumber(fromRange.pips);
            direction = fromRange.waveDirection;
        } else {
            // 未評価・制限対象外でも、同一番号の親区間を取得できれば記録する。
            ElliotParentWaveData parent;
            ElliotParentWaveCalculator::fill(fromH1.getLatestWave(), parent);
            if (parent.hasParentWave) {
                parentPips = EaTextUtil::snapshotNumber(parent.parentPipsDiff);
                if (parent.parentIsUptrend == 1) {
                    direction = 1;
                } else if (parent.parentIsUptrend == 0) {
                    direction = -1;
                }
            }
        }

        EaTextUtil::appendField(fromText, "H1_PARENT_DIRECTION", IntegerToString(direction));
        EaTextUtil::appendField(fromText, "H1_PARENT_PIPS", parentPips);
        bool hasSubwave = latest.subElliotIndex != 0 || latest.subElliotLabel != "";
        EaTextUtil::appendField(fromText, "H1_HAS_SUBWAVE", IntegerToString((int)hasSubwave));
        if (hasSubwave) {
            EaTextUtil::appendField(fromText, "H1_SUB_INDEX", IntegerToString(latest.subElliotIndex));
            EaTextUtil::appendField(fromText, "H1_SUB_LABEL", latest.subElliotLabel);
            EaTextUtil::appendField(fromText, "H1_SUB_PIPS", EaTextUtil::snapshotNumber(latest.pipsDiff));
        }
    }
};

#endif // MSTNG_EA_H1_RANGE_SNAPSHOT_BUILDER_MQH
