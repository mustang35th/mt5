//+------------------------------------------------------------------+
//|                           ElliotPriceMovementSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PRICE_MOVEMENT_SNAPSHOT_BUILDER_MQH
#define MSTNG_ELLIOT_PRICE_MOVEMENT_SNAPSHOT_BUILDER_MQH

#include <Mstng\Oscillator\PriceMovementInfo.mqh>

/**
 * アラートとM5観測で値動きとスプレッド比率の有効性を個別に確認する。
 */
class ElliotPriceMovementSnapshotBuilder {
public:
    /**
     * 表示・メールと同じ確定済みの値動きを再計算せずに保存する。
     * @param fromEntity 今回の保存用に初期化した時間足別データ
     */
    template<typename TimeFrameEntity>
    static void fillPriceMovement(const PriceMovementInfo &priceMovement, TimeFrameEntity &fromEntity) {
        if (isPriceMovementSnapshotValid(priceMovement)) {
            fromEntity.isPriceMovementValid = 1;
            fromEntity.priceMovementLevel = (int)priceMovement.level;
            fromEntity.priceMovementAverageRangePips = priceMovement.averageRangePips;
            fromEntity.priceMovementReferenceAtrPips = priceMovement.referenceAtrPips;
            fromEntity.priceMovementActivityRatio = priceMovement.activityRatio;
            fromEntity.priceMovementReferenceBarTime = (long)priceMovement.referenceBarTime;
            if (priceMovement.isSpreadValid
                    && MathIsValidNumber(priceMovement.rangeSpreadRatio)
                    && priceMovement.rangeSpreadRatio != EMPTY_VALUE
                    && priceMovement.rangeSpreadRatio >= 0.0) {
                fromEntity.isPriceMovementSpreadValid = 1;
                fromEntity.priceMovementRangeSpreadRatio = priceMovement.rangeSpreadRatio;
            }
        }
    }

private:
    /**
     * 任意項目の値動きを保存可能か確認する。不正値は他の分析の保存を妨げない。
     *
     * @param fromInfo 分析時に確定した値動き。
     * @return 値幅・ATR・活動度・対象足時刻が有効な場合true。
     */
    static bool isPriceMovementSnapshotValid(const PriceMovementInfo &fromInfo) {
        return fromInfo.isValid
            && fromInfo.level >= PRICE_MOVEMENT_CALM
            && fromInfo.level <= PRICE_MOVEMENT_ACTIVE
            && MathIsValidNumber(fromInfo.averageRangePips)
            && fromInfo.averageRangePips != EMPTY_VALUE
            && fromInfo.averageRangePips >= 0.0
            && MathIsValidNumber(fromInfo.referenceAtrPips)
            && fromInfo.referenceAtrPips != EMPTY_VALUE
            && fromInfo.referenceAtrPips > 0.0
            && MathIsValidNumber(fromInfo.activityRatio)
            && fromInfo.activityRatio != EMPTY_VALUE
            && fromInfo.activityRatio >= 0.0
            && fromInfo.referenceBarTime > 0;
    }
};

#endif
