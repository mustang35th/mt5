//+------------------------------------------------------------------+
//|                                    ElliotTimeFrameHashFields.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIME_FRAME_HASH_FIELDS_MQH
#define MSTNG_ELLIOT_TIME_FRAME_HASH_FIELDS_MQH

#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>

/**
 * アラートと観測で共通の時間足項目を保存順に連結する。
 * アラートは長さ付き、観測は型付きの従来形式を維持する。
 */
class ElliotTimeFrameHashFields {
public:
    /**
     * 観測用ならtrue、アラート用ならfalseを指定する。
     */
    ElliotTimeFrameHashFields(const bool fromObservation) {
        this.observation = fromObservation;
    }

    /**
     * 波動の共通項目を追加する。対象足フラグは各保存元で指定する。
     */
    void appendWave(string &fromSourceText, const ZigZagElliotTimeFrameEntity &fromEntity, const int fromFrameFlag) {
        this.appendInteger(fromSourceText, fromEntity.timeFrame);
        this.appendText(fromSourceText, fromEntity.timeFrameText);
        this.appendInteger(fromSourceText, fromEntity.timeFrameOrder);
        this.appendInteger(fromSourceText, fromFrameFlag);
        this.appendInteger(fromSourceText, fromEntity.isBuy);
        this.appendText(fromSourceText, fromEntity.buySellLabel);
        this.appendInteger(fromSourceText, fromEntity.waveCount);
        this.appendInteger(fromSourceText, fromEntity.latestWaveIndex);
        this.appendInteger(fromSourceText, fromEntity.isWaveConfirmed);
        this.appendInteger(fromSourceText, fromEntity.isWaveMotive);
        this.appendInteger(fromSourceText, fromEntity.isWaveUptrend);
        this.appendText(fromSourceText, fromEntity.waveTrendLabel);
        this.appendText(fromSourceText, fromEntity.previousLastElliotLabel);
        this.appendInteger(fromSourceText, fromEntity.pointCount);
        this.appendInteger(fromSourceText, fromEntity.latestElliotIndex);
        this.appendText(fromSourceText, fromEntity.latestElliotLabel);
        this.appendInteger(fromSourceText, fromEntity.latestSubElliotIndex);
        this.appendText(fromSourceText, fromEntity.latestSubElliotLabel);
    }

    /**
     * 前足と現在足の価格、FE、オシレーターを追加する。
     */
    void appendIndicators(string &fromSourceText, const ZigZagElliotTimeFrameEntity &fromEntity) {
        this.appendDouble(fromSourceText, fromEntity.previousOpen);
        this.appendDouble(fromSourceText, fromEntity.previousHigh);
        this.appendDouble(fromSourceText, fromEntity.previousLow);
        this.appendDouble(fromSourceText, fromEntity.previousClose);
        this.appendDouble(fromSourceText, fromEntity.currentOpen);
        this.appendDouble(fromSourceText, fromEntity.currentHigh);
        this.appendDouble(fromSourceText, fromEntity.currentLow);
        this.appendDouble(fromSourceText, fromEntity.currentClose);
        this.appendInteger(fromSourceText, fromEntity.isFiboExpansionAvailable);
        this.appendDouble(fromSourceText, fromEntity.fe618Price);
        this.appendDouble(fromSourceText, fromEntity.fe1000Price);
        this.appendDouble(fromSourceText, fromEntity.fe1272Price);
        this.appendDouble(fromSourceText, fromEntity.fe1618Price);
        this.appendDouble(fromSourceText, fromEntity.fe2000Price);
        this.appendDouble(fromSourceText, fromEntity.distanceToFe2000Pips);
        this.appendInteger(fromSourceText, fromEntity.oscillatorCount);
        this.appendInteger(fromSourceText, fromEntity.isOscillatorBuy);
        this.appendInteger(fromSourceText, fromEntity.stochasticMainOrder);
        this.appendText(fromSourceText, fromEntity.stochasticMainOrderText);
        this.appendText(fromSourceText, fromEntity.stochasticMainDirectionText);
        this.appendInteger(fromSourceText, fromEntity.stochasticShortCount);
        this.appendDouble(fromSourceText, fromEntity.stochasticShortMain);
        this.appendDouble(fromSourceText, fromEntity.stochasticShortSignal);
        this.appendInteger(fromSourceText, fromEntity.stochasticMiddleCount);
        this.appendDouble(fromSourceText, fromEntity.stochasticMiddleMain);
        this.appendDouble(fromSourceText, fromEntity.stochasticMiddleSignal);
        this.appendInteger(fromSourceText, fromEntity.stochasticLongCount);
        this.appendDouble(fromSourceText, fromEntity.stochasticLongMain);
        this.appendDouble(fromSourceText, fromEntity.stochasticLongSignal);
        this.appendInteger(fromSourceText, fromEntity.gmmaTrendCount);
        this.appendInteger(fromSourceText, fromEntity.gmmaCrossCount);
        this.appendDouble(fromSourceText, fromEntity.ema30);
        this.appendDouble(fromSourceText, fromEntity.ema60);
        this.appendDouble(fromSourceText, fromEntity.ema30Ema60DiffPips);
        this.appendDouble(fromSourceText, fromEntity.atr14Pips);
    }

    /**
     * EMA200の値と判定を追加する。
     */
    void appendEma200(string &fromSourceText, const ZigZagElliotTimeFrameEntity &fromEntity) {
        this.appendDouble(fromSourceText, fromEntity.ema200Close1);
        this.appendDouble(fromSourceText, fromEntity.ema200Shift1);
        this.appendDouble(fromSourceText, fromEntity.ema200Compare);
        this.appendDouble(fromSourceText, fromEntity.ema200SlopePips);
        this.appendDouble(fromSourceText, fromEntity.ema200CloseDiffPips);
        this.appendInteger(fromSourceText, fromEntity.ema200ClosePosition);
        this.appendInteger(fromSourceText, fromEntity.ema200SlopeDirection);
        this.appendInteger(fromSourceText, fromEntity.ema200UpCount);
        this.appendInteger(fromSourceText, fromEntity.ema200DownCount);
        this.appendInteger(fromSourceText, fromEntity.ema200TrendCount);
        this.appendInteger(fromSourceText, fromEntity.isEma200Buy);
        this.appendInteger(fromSourceText, fromEntity.isEma200Sell);
    }

    /**
     * 値動き8項目を追加する。観測でも小数は16桁を使う。
     */
    void appendPriceMovementHashValues(string &fromSourceText, const ZigZagElliotTimeFrameEntity &fromEntity) {
        this.appendInteger(fromSourceText, fromEntity.isPriceMovementValid);
        this.appendInteger(fromSourceText, fromEntity.priceMovementLevel);
        this.appendDouble(fromSourceText, fromEntity.priceMovementAverageRangePips, 16);
        this.appendDouble(fromSourceText, fromEntity.priceMovementReferenceAtrPips, 16);
        this.appendDouble(fromSourceText, fromEntity.priceMovementActivityRatio, 16);
        this.appendInteger(fromSourceText, fromEntity.isPriceMovementSpreadValid);
        this.appendDouble(fromSourceText, fromEntity.priceMovementRangeSpreadRatio, 16);
        this.appendDateTime(fromSourceText, (datetime)fromEntity.priceMovementReferenceBarTime);
    }

    /**
     * 親波12項目を追加する。観測でも小数は16桁を使う。
     */
    void appendParentWaveHashValues(string &fromSourceText, const ZigZagElliotTimeFrameEntity &fromEntity) {
        this.appendText(fromSourceText, fromEntity.parentInfoStatus);
        this.appendInteger(fromSourceText, fromEntity.parentWaveIndex);
        this.appendText(fromSourceText, fromEntity.parentWaveLabel);
        this.appendInteger(fromSourceText, fromEntity.parentIsUptrend);
        this.appendDouble(fromSourceText, fromEntity.parentPipsDiff, 16);
        this.appendText(fromSourceText, fromEntity.parentRatioStatus);
        this.appendText(fromSourceText, fromEntity.parentRatioType);
        this.appendDouble(fromSourceText, fromEntity.parentRatio, 16);
        this.appendDateTime(fromSourceText, fromEntity.parentStartTime);
        this.appendDateTime(fromSourceText, fromEntity.parentEndTime);
        this.appendDouble(fromSourceText, fromEntity.parentStartRate, 16);
        this.appendDouble(fromSourceText, fromEntity.parentEndRate, 16);
    }

    /**
     * アラートの長さ付き文字列を追加する。
     */
    static void appendAlertValue(string &fromText, const string fromValue) {
        fromText += "|" + IntegerToString(StringLen(fromValue)) + ":" + fromValue;
    }

    /**
     * 観測の文字列だけを正規化して型を付ける。
     */
    void appendText(string &fromText, const string fromValue) {
        if (!this.observation) {
            appendAlertValue(fromText, fromValue);

            return;
        }

        string value = ElliotSnapshotValue::normalizeText(fromValue);
        fromText += "|S" + IntegerToString(StringLen(value));
        fromText += ":" + value;
    }

    /**
     * 整数を追加する。
     */
    void appendInteger(string &fromText, const int fromValue) {
        if (this.observation) {
            fromText += "|I" + IntegerToString(fromValue);
        } else {
            appendAlertValue(fromText, IntegerToString(fromValue));
        }
    }

    /**
     * 時刻は64ビットのまま変換する。
     */
    void appendDateTime(string &fromText, const datetime fromValue) {
        if (this.observation) {
            fromText += "|T" + StringFormat("%I64d", (long)fromValue);
        } else {
            appendAlertValue(fromText, IntegerToString((long)fromValue));
        }
    }

    /**
     * 観測は項目ごとの指定桁数、アラートは常に16桁で追加する。
     */
    void appendDouble(string &fromText, const double fromValue, const int fromObservationDigits = 8) {
        if (this.observation) {
            fromText += "|D" + DoubleToString(fromValue, fromObservationDigits);
        } else {
            appendAlertValue(fromText, DoubleToString(fromValue, 16));
        }
    }

private:
    /** 観測の型付き形式を使う場合true。 */
    bool observation;
};

#endif // MSTNG_ELLIOT_TIME_FRAME_HASH_FIELDS_MQH
