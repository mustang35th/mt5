//+------------------------------------------------------------------+
//|                                  ZigZagElliotTimeFrameMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertTimeFrame.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_TIME_FRAME_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_TIME_FRAME_MAPPER_MQH

#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>

/**
 * 保存先の列順に合わせ、共通の時間足項目をグループ単位でバインドする。
 */
class ZigZagElliotTimeFrameMapper {
public:
    /**
     * 時間足を保存し、次の列へ進める。
     */
    static bool bindTimeFrame(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrame)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameText)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.timeFrameOrder);
    }

    /**
     * 波動を保存し、次の列へ進める。
     */
    static bool bindWave(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.isBuy)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.buySellLabel)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.waveCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.latestWaveIndex)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveConfirmed)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveMotive)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isWaveUptrend)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.waveTrendLabel)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.previousLastElliotLabel)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.pointCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.latestElliotIndex)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.latestElliotLabel)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.latestSubElliotIndex)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.latestSubElliotLabel);
    }

    /**
     * 前足と現在足の四本値を保存し、次の列へ進める。
     */
    static bool bindPrices(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.previousOpen)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.previousHigh)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.previousLow)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.previousClose)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.currentOpen)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.currentHigh)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.currentLow)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.currentClose);
    }

    /**
     * フィボナッチ拡張を保存し、次の列へ進める。
     */
    static bool bindExpansion(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.isFiboExpansionAvailable)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.fe618Price)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.fe1000Price)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.fe1272Price)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.fe1618Price)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.fe2000Price)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.distanceToFe2000Pips);
    }

    /**
     * オシレーターを保存し、次の列へ進める。
     */
    static bool bindOscillators(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.oscillatorCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isOscillatorBuy)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainOrder)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainOrderText)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMainDirectionText)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortMain)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticShortSignal)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleMain)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticMiddleSignal)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongMain)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.stochasticLongSignal);
    }

    /**
     * GMMA・EMA・ATRを保存し、次の列へ進める。
     */
    static bool bindTrend(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaTrendCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.gmmaCrossCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema30)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema60)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema30Ema60DiffPips)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.atr14Pips);
    }

    /**
     * 値動きを保存し、次の列へ進める。
     */
    static bool bindPriceMovement(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementValid)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementLevel)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementAverageRangePips)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceAtrPips)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementActivityRatio)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isPriceMovementSpreadValid)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementRangeSpreadRatio)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.priceMovementReferenceBarTime);
    }

    /**
     * EMA200を保存し、次の列へ進める。
     */
    static bool bindEma200(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Close1)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Shift1)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200Compare)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200SlopePips)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200CloseDiffPips)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200ClosePosition)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200SlopeDirection)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200UpCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200DownCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.ema200TrendCount)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Buy)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.isEma200Sell);
    }

    /**
     * 作成日時を保存し、次の列へ進める。
     */
    static bool bindCreatedAt(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt)
            && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText);
    }

    /**
     * 四本値からATRまでの連続した共通列を保存する。
     */
    static bool bindIndicators(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity) {
        return bindPrices(fromRequestHandle, index, fromEntity)
            && bindExpansion(fromRequestHandle, index, fromEntity)
            && bindOscillators(fromRequestHandle, index, fromEntity)
            && bindTrend(fromRequestHandle, index, fromEntity);
    }

    /**
     * 親波12列を保存する。観測では親情報がないときに比率種別・比率もNULLにする。
     */
    static bool bindParentWave(const int fromRequestHandle, int &index,
            const ZigZagElliotTimeFrameEntity &fromEntity, const bool fromRequireParent) {
        bool isBound = true;
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentInfoStatus);
        }
        if (isBound && fromEntity.parentInfoStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveIndex)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentWaveLabel)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentIsUptrend)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentPipsDiff);
        } else {
            index += 4;
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioStatus);
        }
        if (isBound && (!fromRequireParent || fromEntity.parentInfoStatus == "AVAILABLE") && fromEntity.parentRatioType != "") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatioType);
        } else {
            index += 1;
        }
        if (isBound && (!fromRequireParent || fromEntity.parentInfoStatus == "AVAILABLE") && fromEntity.parentRatioStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentRatio);
        } else {
            index += 1;
        }
        if (isBound && fromEntity.parentInfoStatus == "AVAILABLE") {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentStartRate)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.parentEndRate);
        } else {
            index += 4;
        }

        return isBound;
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_TIME_FRAME_MAPPER_MQH
