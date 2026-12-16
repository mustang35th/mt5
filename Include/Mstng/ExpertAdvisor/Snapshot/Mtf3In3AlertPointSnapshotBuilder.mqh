//+------------------------------------------------------------------+
//|                             Mtf3In3AlertPointSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MTF3_IN3_ALERT_POINT_SNAPSHOT_BUILDER_MQH
#define MSTNG_MTF3_IN3_ALERT_POINT_SNAPSHOT_BUILDER_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertPointEntity.mqh>
#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>

/**
 * アラートの時間足別に最新波動のポイントとシグナル基準点を保存配列へ追加する。
 */
class Mtf3In3AlertPointSnapshotBuilder {
public:
    /**
     * 対象時間足の最新Waveポイントを配列へ追加する。
     *
     * @param fromElliot 対象時間足のElliott分析
     * @param fromLatestWave 最新Wave
     * @param fromSignalReferencePoint シグナル基準ポイント
     * @param fromCurrentTimeFrame アラートの現在時間足
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntities 追加先配列
     * @return 全ポイントを追加できた場合true
     */
    static bool appendPoints(
        Elliot *fromElliot,
        Wave *fromLatestWave,
        ZigZagPoint *fromSignalReferencePoint,
        const ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const datetime fromCreatedAt,
        ZigZagElliotAlertPointEntity &fromEntities[]
    ) {
        int pointCount = fromLatestWave.zigZagPointList.Total();

        if (pointCount <= 0) {
            return false;
        }

        bool isCurrentTimeFrame =
            fromElliot.marketContext.timeFrame == fromCurrentTimeFrame;

        for (int i = 0; i < pointCount; i++) {
            ZigZagPoint *point = fromLatestWave.zigZagPointList.At(i);

            if (point == NULL) {
                return false;
            }

            bool isSignalReference = isCurrentTimeFrame
                && fromSignalReferencePoint != NULL
                && point.barTime == fromSignalReferencePoint.barTime;
            ZigZagElliotAlertPointEntity pointEntity;
            buildPoint(
                point,
                fromElliot.marketContext.timeFrame,
                i,
                pointCount,
                isSignalReference,
                fromCreatedAt,
                pointEntity
            );

            int entityIndex = ArraySize(fromEntities);

            if (ArrayResize(fromEntities, entityIndex + 1)
                    != entityIndex + 1) {
                return false;
            }

            fromEntities[entityIndex] = pointEntity;
        }

        return true;
    }

private:
    /**
     * 1つのZigZagポイントを生成する。
     *
     * @param fromPoint 元のZigZagポイント
     * @param fromTimeFrame 親時間足
     * @param fromPointOrder 最新Wave内の順序。0が最古
     * @param fromPointCount 最新Waveのポイント数
     * @param fromIsSignalReference シグナル基準ポイントの場合true
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntity 生成先
     */
    static void buildPoint(
        ZigZagPoint *fromPoint,
        const ENUM_TIMEFRAMES fromTimeFrame,
        const int fromPointOrder,
        const int fromPointCount,
        const bool fromIsSignalReference,
        const datetime fromCreatedAt,
        ZigZagElliotAlertPointEntity &fromEntity
    ) {
        ZeroMemory(fromEntity);

        bool isFibonacciAvailable = fromPointOrder >= 2
            && fromPointOrder % 2 == 0;
        bool isFibonacciExpansionAvailable = fromPointOrder >= 3
            && fromPointOrder % 2 != 0;

        fromEntity.id = 0;
        fromEntity.alertTimeFrameId = 0;
        fromEntity.timeFrame = (int)fromTimeFrame;
        fromEntity.pointOrder = fromPointOrder;
        fromEntity.isLatest = ElliotSnapshotValue::boolToInteger(
            fromPointOrder == fromPointCount - 1
        );
        fromEntity.isSignalReference = ElliotSnapshotValue::boolToInteger(
            fromIsSignalReference
        );
        fromEntity.rate = fromPoint.rate;
        fromEntity.barIndex = fromPoint.barIndex;
        fromEntity.barTime = fromPoint.barTime;
        fromEntity.barTimeText = ElliotSnapshotValue::formatDateTime(fromPoint.barTime);
        fromEntity.isBarTimeNextAvailable = ElliotSnapshotValue::boolToInteger(
            fromPoint.barTimeNext > 0
        );
        fromEntity.barTimeNext = fromPoint.barTimeNext;
        fromEntity.barTimeNextText = ElliotSnapshotValue::formatDateTime(
            fromPoint.barTimeNext
        );
        fromEntity.waveBarsFromStart = fromPoint.waveBarsFromStart;
        fromEntity.isPeak = ElliotSnapshotValue::boolToInteger(fromPoint.isPeak);
        fromEntity.isAddedPoint = ElliotSnapshotValue::boolToInteger(fromPoint.isAddedPoint);
        fromEntity.pipsDiff = fromPoint.pipsDiff;
        fromEntity.isFibonacciAvailable = ElliotSnapshotValue::boolToInteger(
            isFibonacciAvailable
        );
        fromEntity.fibonacciPercent = fromPoint.fibonacciPercent;
        fromEntity.fiboDepthZone = (int)fromPoint.fiboDepthZone;
        fromEntity.fiboDepthZoneLabel = ElliotSnapshotValue::normalizeText(
            fromPoint.fiboDepthZoneLabel
        );
        fromEntity.isFibonacciExpansionAvailable = ElliotSnapshotValue::boolToInteger(
            isFibonacciExpansionAvailable
        );
        fromEntity.fibonacciExpansionPercent =
            fromPoint.fibonacciExpansionPercent;
        fromEntity.isElliotAlphabet = ElliotSnapshotValue::boolToInteger(
            fromPoint.isElliotAlphabet
        );
        fromEntity.elliotIndex = fromPoint.elliotIndex;
        fromEntity.elliotLabel = ElliotSnapshotValue::normalizeText(fromPoint.elliotLabel);
        string subElliotLabel = ElliotSnapshotValue::normalizeText(fromPoint.subElliotLabel);
        fromEntity.isSubElliotAvailable = ElliotSnapshotValue::boolToInteger(
            subElliotLabel != ""
                || fromPoint.subElliotIndex != 0
        );
        fromEntity.subElliotIndex = fromPoint.subElliotIndex;
        fromEntity.subElliotLabel = subElliotLabel;
        string orgElliotLabel = ElliotSnapshotValue::normalizeText(fromPoint.orgElliotLabel);
        fromEntity.isOriginalElliotAvailable = ElliotSnapshotValue::boolToInteger(
            orgElliotLabel != ""
                || fromPoint.orgElliotIndex != 0
        );
        fromEntity.orgElliotIndex = fromPoint.orgElliotIndex;
        fromEntity.orgElliotLabel = orgElliotLabel;
        fromEntity.isCorrect = ElliotSnapshotValue::boolToInteger(fromPoint.isCorrect);
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = ElliotSnapshotValue::formatDateTime(fromCreatedAt);
    }
};

#endif
