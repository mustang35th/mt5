//+------------------------------------------------------------------+
//|                               ElliotTimeFrameSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIME_FRAME_SNAPSHOT_BUILDER_MQH
#define MSTNG_ELLIOT_TIME_FRAME_SNAPSHOT_BUILDER_MQH

#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotOscillatorSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotParentWaveSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>

/**
 * アラートと観測の時間足別データに共通する波動情報を設定する。
 */
class ElliotTimeFrameSnapshotBuilder {
public:
    /**
     * 時間足と売買方向、最新波動とその終点のラベルを設定する。
     * @param fromSaveParent アラートまたはM5観測で親波を保存する場合true
     */
    template<typename TimeFrameEntity>
    static void fillWave(Elliot *fromElliot, Wave *fromLatestWave, ZigZagPoint *fromLatestPoint,
            const int fromTimeFrameOrder, const bool fromSaveParent, TimeFrameEntity &fromEntity,
            const bool fromAllowAddedEnd = false) {
        fromEntity.timeFrame = (int)fromElliot.marketContext.timeFrame;
        fromEntity.timeFrameText = ElliotSnapshotValue::normalizeText(
            fromElliot.marketContext.timeFrameLabel
        );
        fromEntity.timeFrameOrder = fromTimeFrameOrder;
        fromEntity.isBuy = ElliotSnapshotValue::boolToInteger(fromElliot.isBuy);
        fromEntity.buySellLabel = ElliotSnapshotValue::normalizeText(fromElliot.buySellLabel);
        fromEntity.waveCount = fromElliot.waveList.Total();
        fromEntity.latestWaveIndex = fromLatestWave.index;
        fromEntity.isWaveConfirmed = ElliotSnapshotValue::boolToInteger(
            fromLatestWave.isConfirmed
        );
        fromEntity.isWaveMotive = ElliotSnapshotValue::boolToInteger(fromLatestWave.isMotive);
        fromEntity.isWaveUptrend = ElliotSnapshotValue::boolToInteger(
            fromLatestWave.isUptrend
        );
        fromEntity.waveTrendLabel = ElliotSnapshotValue::normalizeText(
            fromLatestWave.trendLabel
        );
        fromEntity.previousLastElliotLabel = ElliotSnapshotValue::normalizeText(
            fromLatestWave.previousLastElliotLabel
        );
        fromEntity.pointCount = fromLatestWave.zigZagPointList.Total();
        fromEntity.latestElliotIndex = fromLatestPoint.elliotIndex;
        fromEntity.latestElliotLabel = ElliotSnapshotValue::normalizeText(
            fromLatestPoint.elliotLabel
        );
        fromEntity.latestSubElliotIndex = fromLatestPoint.subElliotIndex;
        fromEntity.latestSubElliotLabel = ElliotSnapshotValue::normalizeText(
            fromLatestPoint.subElliotLabel
        );

        if (fromSaveParent) {
            ElliotParentWaveSnapshotBuilder::fillParentWave(fromLatestWave, fromLatestPoint, fromEntity,
                fromAllowAddedEnd);
        }
    }

    /**
     * 分析時点のフィボナッチ拡張価格と残りの値幅を設定する。
     */
    template<typename TimeFrameEntity>
    static void fillFibonacci(Elliot *fromElliot, TimeFrameEntity &fromEntity) {
        FiboExpansionPriceInfo *fiboInfo =
            &(fromElliot.fiboExpansionPriceInfo);

        fromEntity.isFiboExpansionAvailable = ElliotSnapshotValue::boolToInteger(
            fiboInfo.FE618Price > 0.0 && fiboInfo.FE2000Price > 0.0
        );
        fromEntity.fe618Price = fiboInfo.FE618Price;
        fromEntity.fe1000Price = fiboInfo.FE1000Price;
        fromEntity.fe1272Price = fiboInfo.FE1272Price;
        fromEntity.fe1618Price = fiboInfo.FE1618Price;
        fromEntity.fe2000Price = fiboInfo.FE2000Price;
        fromEntity.distanceToFe2000Pips =
            fiboInfo.DistanceToFE2000Pips;
    }

    /**
     * 四本値、フィボナッチ、オシレーターを保存順に設定する。値動きはアラートとM5観測に限る。
     */
    template<typename TimeFrameEntity>
    static void fillIndicators(Elliot *fromElliot, const bool fromSavePriceMovement, TimeFrameEntity &fromEntity) {
        ElliotOscillatorSnapshotBuilder::fillPrices(fromElliot, fromEntity);
        fillFibonacci(fromElliot, fromEntity);
        ElliotOscillatorSnapshotBuilder::fillOscillator(&(fromElliot.oscillator), fromSavePriceMovement, fromEntity);
    }

    /**
     * 各保存先の固有項目を含めて設定した後、作成日時を記録しポイントの有無を返す。
     */
    template<typename TimeFrameEntity>
    static bool finishTimeFrame(const datetime fromCreatedAt, TimeFrameEntity &fromEntity) {
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = ElliotSnapshotValue::formatDateTime(fromCreatedAt);

        return fromEntity.pointCount > 0;
    }
};

#endif
