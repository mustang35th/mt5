//+------------------------------------------------------------------+
//|                              ElliotOscillatorSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_OSCILLATOR_SNAPSHOT_BUILDER_MQH
#define MSTNG_ELLIOT_OSCILLATOR_SNAPSHOT_BUILDER_MQH

#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotPriceMovementSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>

/**
 * アラートと観測の時間足別データに価格とオシレーターの分析結果を設定する。
 */
class ElliotOscillatorSnapshotBuilder {
public:
    /**
     * 前足と現在足の四本値を保存する。
     */
    template<typename TimeFrameEntity>
    static void fillPrices(Elliot *fromElliot, TimeFrameEntity &fromEntity) {
        fromEntity.previousOpen = fromElliot.previousOhlcInfo.open;
        fromEntity.previousHigh = fromElliot.previousOhlcInfo.high;
        fromEntity.previousLow = fromElliot.previousOhlcInfo.low;
        fromEntity.previousClose = fromElliot.previousOhlcInfo.close;
        fromEntity.currentOpen = fromElliot.currentOhlcInfo.open;
        fromEntity.currentHigh = fromElliot.currentOhlcInfo.high;
        fromEntity.currentLow = fromElliot.currentOhlcInfo.low;
        fromEntity.currentClose = fromElliot.currentOhlcInfo.close;
    }

    /**
     * 分析済みの指標値を保存する。
     * @param fromSavePriceMovement 値動きの保存に対応する場合true
     */
    template<typename TimeFrameEntity>
    static void fillOscillator(Oscillator *oscillator, const bool fromSavePriceMovement,
            TimeFrameEntity &fromEntity) {
        Ema200 *ema200 = &(oscillator.ema200);

        fromEntity.oscillatorCount = oscillator.oscillatorCount;
        fromEntity.isOscillatorBuy = ElliotSnapshotValue::boolToInteger(oscillator.isBuy);
        fromEntity.stochasticMainOrder =
            (int)oscillator.stochasticMainOrder;
        fromEntity.stochasticMainOrderText = ElliotSnapshotValue::normalizeText(
            oscillator.getStochasticMainOrderText()
        );
        fromEntity.stochasticMainDirectionText = ElliotSnapshotValue::normalizeText(
            oscillator.getStochasticMainOrderDirectionText()
        );
        fromEntity.stochasticShortCount = oscillator.stochasticShort.count;
        fromEntity.stochasticShortMain = oscillator.stochasticShort.main0;
        fromEntity.stochasticShortSignal =
            oscillator.stochasticShort.signal0;
        fromEntity.stochasticMiddleCount =
            oscillator.stochasticMiddle.count;
        fromEntity.stochasticMiddleMain = oscillator.stochasticMiddle.main0;
        fromEntity.stochasticMiddleSignal =
            oscillator.stochasticMiddle.signal0;
        fromEntity.stochasticLongCount = oscillator.stochasticLong.count;
        fromEntity.stochasticLongMain = oscillator.stochasticLong.main0;
        fromEntity.stochasticLongSignal = oscillator.stochasticLong.signal0;
        fromEntity.gmmaTrendCount = oscillator.gmmaTrendCount;
        fromEntity.gmmaCrossCount = oscillator.gmmaCrossCount;
        fromEntity.ema30 = oscillator.ema30;
        fromEntity.ema60 = oscillator.ema60;
        fromEntity.ema30Ema60DiffPips = oscillator.ema30Ema60DiffPips;
        fromEntity.atr14Pips = oscillator.atr14;

        if (fromSavePriceMovement) {
            ElliotPriceMovementSnapshotBuilder::fillPriceMovement(oscillator.priceMovement, fromEntity);
        }

        fromEntity.ema200Close1 = ema200.close1;
        fromEntity.ema200Shift1 = ema200.ema200Shift1;
        fromEntity.ema200Compare = ema200.ema200Compare;
        fromEntity.ema200SlopePips = ema200.slopePips;
        fromEntity.ema200CloseDiffPips = ema200.closeEma200DiffPips;
        fromEntity.ema200ClosePosition = (int)ema200.closePosition;
        fromEntity.ema200SlopeDirection = (int)ema200.slopeDirection;
        fromEntity.ema200UpCount = ema200.upCount;
        fromEntity.ema200DownCount = ema200.downCount;
        fromEntity.ema200TrendCount = ema200.trendCount;
        fromEntity.isEma200Buy = ElliotSnapshotValue::boolToInteger(ema200.isBuy);
        fromEntity.isEma200Sell = ElliotSnapshotValue::boolToInteger(ema200.isSell);
    }
};

#endif
