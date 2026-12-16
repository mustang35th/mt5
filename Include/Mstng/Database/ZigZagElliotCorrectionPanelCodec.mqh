//+------------------------------------------------------------------+
//|                             ZigZagElliotCorrectionPanelCodec.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CORRECTION_PANEL_CODEC_MQH
#define MSTNG_CORRECTION_PANEL_CODEC_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>

/**
 * 検証時点の波動パネルを版付きの長さ指定文字列へ固定する。
 * 区切り文字・改行・日本語をそのまま保持し、破損・未知の版は復元しない。
 * V1の列順は固定。表示DTOに項目が増えても既存の保存値を読み替えない。
 */
class ZigZagElliotCorrectionPanelCodec {
public:
    /**
     * 取得済み行だけを保存する。選択や前後移動などの操作状態は保存しない。
     */
    static bool encode(const ElliotPanelData &fromData, string &fromPayload) {
        fromPayload = "";
        if (fromData.rowCount <= 0 || fromData.rowCount > 8) {
            return false;
        }

        for (int i = 0; i < fromData.rowCount; i++) {
            if (fromData.frames[i].extraCount < 0 || fromData.frames[i].extraCount > 8) {
                return false;
            }
        }

        put(fromPayload, "ELLIOT_PANEL_V1");
        put(fromPayload, fromData.title);
        put(fromPayload, fromData.symbolName);
        put(fromPayload, fromData.headerTime);
        put(fromPayload, fromData.metadata);
        put(fromPayload, fromData.hint);
        put(fromPayload, fromData.status);
        put(fromPayload, IntegerToString((long)fromData.digits));
        put(fromPayload, IntegerToString((long)fromData.showParentWave));
        put(fromPayload, fromData.h1RangeTargetText);
        put(fromPayload, fromData.h1RangeValueText);
        put(fromPayload, fromData.h1RangeThresholdText);
        put(fromPayload, fromData.h1RangeRemainingText);
        put(fromPayload, fromData.h1RangeRemainingTooltip);
        put(fromPayload, IntegerToString((long)fromData.h1RangeRemainingColor));
        put(fromPayload, IntegerToString((long)fromData.rowCount));
        for (int i = 0; i < fromData.rowCount; i++) {
            put(fromPayload, IntegerToString((long)fromData.frames[i].timeFrame));
            put(fromPayload, fromData.frames[i].row.timeFrameLabel);
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasData));
            put(fromPayload, fromData.frames[i].row.mainWave);
            put(fromPayload, fromData.frames[i].row.subWave);
            put(fromPayload, fromData.frames[i].row.originalWave);
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isUptrend));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isBuy));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isConfirmed));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isAdded));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isEma200Buy));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isEma200Sell));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.isPriceMovementValid));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.priceMovementLevel));
            put(fromPayload, DoubleToString(fromData.frames[i].row.priceMovementActivityRatio, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasPriceMovementActivityRatio));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.gmmaTrendCount));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasGmmaTrendCount));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.gmmaCrossCount));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasGmmaCrossCount));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.originalWaveIndex));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.previousMotiveSubElliotIndex));
            put(fromPayload, DoubleToString(fromData.frames[i].row.pointPipsDiff, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasPointPipsDiff));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.rangeWarning));
            put(fromPayload, fromData.frames[i].row.rangeWarningText);
            put(fromPayload, DoubleToString(fromData.frames[i].row.pointFibonacciPercent, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasPointFibonacciPercent));
            put(fromPayload, DoubleToString(fromData.frames[i].row.pointFibonacciExpansionPercent, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasPointFibonacciExpansionPercent));
            put(fromPayload, DoubleToString(fromData.frames[i].row.pointRate, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasPointRate));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasParentWave));
            put(fromPayload, fromData.frames[i].row.parentInfoStatus);
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.parentWaveIndex));
            put(fromPayload, fromData.frames[i].row.parentWaveLabel);
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.parentIsUptrend));
            put(fromPayload, DoubleToString(fromData.frames[i].row.parentPipsDiff, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.hasParentRatio));
            put(fromPayload, DoubleToString(fromData.frames[i].row.parentRatio, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.parentStartTime));
            put(fromPayload, IntegerToString((long)fromData.frames[i].row.parentEndTime));
            put(fromPayload, DoubleToString(fromData.frames[i].row.parentStartRate, 16));
            put(fromPayload, DoubleToString(fromData.frames[i].row.parentEndRate, 16));
            put(fromPayload, IntegerToString((long)fromData.frames[i].pointTime));
            put(fromPayload, IntegerToString((long)fromData.frames[i].pointJstTime));
            put(fromPayload, fromData.frames[i].movementTooltip);
            put(fromPayload, fromData.frames[i].jpyPipsText);
            put(fromPayload, fromData.frames[i].jpyPipsTooltip);
            put(fromPayload, IntegerToString((long)fromData.frames[i].extraCount));
            for (int j = 0; j < fromData.frames[i].extraCount; j++) {
                put(fromPayload, fromData.frames[i].extraLabels[j]);
            }

            for (int j = 0; j < fromData.frames[i].extraCount; j++) {
                put(fromPayload, fromData.frames[i].extraValues[j]);
            }

            for (int j = 0; j < fromData.frames[i].extraCount; j++) {
                put(fromPayload, IntegerToString((long)fromData.frames[i].extraColors[j]));
            }
        }

        put(fromPayload, IntegerToString((long)fromData.strength.enabled));
        put(fromPayload, fromData.strength.title);
        put(fromPayload, fromData.strength.tooltip);
        put(fromPayload, fromData.strength.status);
        put(fromPayload, fromData.strength.baseCurrency);
        put(fromPayload, fromData.strength.quoteCurrency);
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.valid));
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.comparable));
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.baseRank));
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.quoteRank));
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.gap));
        put(fromPayload, IntegerToString((long)fromData.strength.longMedium.delta));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.valid));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.comparable));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.baseRank));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.quoteRank));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.gap));
        put(fromPayload, IntegerToString((long)fromData.strength.mediumShort.delta));
        put(fromPayload, IntegerToString((long)fromData.palette.upColor));
        put(fromPayload, IntegerToString((long)fromData.palette.downColor));
        put(fromPayload, IntegerToString((long)fromData.palette.unconfirmedUpColor));
        put(fromPayload, IntegerToString((long)fromData.palette.unconfirmedDownColor));
        put(fromPayload, IntegerToString((long)fromData.palette.addedColor));
        put(fromPayload, IntegerToString((long)fromData.palette.unknownColor));
        put(fromPayload, IntegerToString((long)fromData.palette.neutralColor));
        put(fromPayload, IntegerToString((long)fromData.palette.movementActiveColor));
        put(fromPayload, IntegerToString((long)fromData.palette.waveUpColor));
        put(fromPayload, IntegerToString((long)fromData.palette.waveDownColor));

        return StringLen(fromPayload) <= 2000000;
    }

    /**
     * 全項目を読み終えた場合だけ出力へ反映し、途中までのデータを表示させない。
     */
    static bool decode(const string fromPayload, ElliotPanelData &fromData) {
        fromData.clear();
        if (StringLen(fromPayload) > 2000000) {
            return false;
        }

        int cursor = 0;
        string version;
        if (!readString(fromPayload, cursor, version) || version != "ELLIOT_PANEL_V1") {
            return false;
        }

        ElliotPanelData value;
        if (!readString(fromPayload, cursor, value.title)
                || !readString(fromPayload, cursor, value.symbolName)
                || !readString(fromPayload, cursor, value.headerTime)
                || !readString(fromPayload, cursor, value.metadata)
                || !readString(fromPayload, cursor, value.hint)
                || !readString(fromPayload, cursor, value.status)
                || !readInt(fromPayload, cursor, value.digits)
                || !readBool(fromPayload, cursor, value.showParentWave)
                || !readString(fromPayload, cursor, value.h1RangeTargetText)
                || !readString(fromPayload, cursor, value.h1RangeValueText)
                || !readString(fromPayload, cursor, value.h1RangeThresholdText)
                || !readString(fromPayload, cursor, value.h1RangeRemainingText)
                || !readString(fromPayload, cursor, value.h1RangeRemainingTooltip)
                || !readColor(fromPayload, cursor, value.h1RangeRemainingColor)
                || !readInt(fromPayload, cursor, value.rowCount)
                || value.rowCount < 0 || value.rowCount > 8) {
            return false;
        }

        for (int i = 0; i < value.rowCount; i++) {
            if (!readInt(fromPayload, cursor, value.frames[i].timeFrame)
                    || !readString(fromPayload, cursor, value.frames[i].row.timeFrameLabel)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasData)
                    || !readString(fromPayload, cursor, value.frames[i].row.mainWave)
                    || !readString(fromPayload, cursor, value.frames[i].row.subWave)
                    || !readString(fromPayload, cursor, value.frames[i].row.originalWave)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isUptrend)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isBuy)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isConfirmed)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isAdded)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isEma200Buy)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isEma200Sell)
                    || !readInt(fromPayload, cursor, value.frames[i].row.isPriceMovementValid)
                    || !readInt(fromPayload, cursor, value.frames[i].row.priceMovementLevel)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.priceMovementActivityRatio)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasPriceMovementActivityRatio)
                    || !readInt(fromPayload, cursor, value.frames[i].row.gmmaTrendCount)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasGmmaTrendCount)
                    || !readInt(fromPayload, cursor, value.frames[i].row.gmmaCrossCount)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasGmmaCrossCount)
                    || !readInt(fromPayload, cursor, value.frames[i].row.originalWaveIndex)
                    || !readInt(fromPayload, cursor, value.frames[i].row.previousMotiveSubElliotIndex)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.pointPipsDiff)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasPointPipsDiff)
                    || !readBool(fromPayload, cursor, value.frames[i].row.rangeWarning)
                    || !readString(fromPayload, cursor, value.frames[i].row.rangeWarningText)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.pointFibonacciPercent)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasPointFibonacciPercent)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.pointFibonacciExpansionPercent)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasPointFibonacciExpansionPercent)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.pointRate)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasPointRate)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasParentWave)
                    || !readString(fromPayload, cursor, value.frames[i].row.parentInfoStatus)
                    || !readInt(fromPayload, cursor, value.frames[i].row.parentWaveIndex)
                    || !readString(fromPayload, cursor, value.frames[i].row.parentWaveLabel)
                    || !readInt(fromPayload, cursor, value.frames[i].row.parentIsUptrend)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.parentPipsDiff)
                    || !readBool(fromPayload, cursor, value.frames[i].row.hasParentRatio)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.parentRatio)
                    || !readTime(fromPayload, cursor, value.frames[i].row.parentStartTime)
                    || !readTime(fromPayload, cursor, value.frames[i].row.parentEndTime)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.parentStartRate)
                    || !readDouble(fromPayload, cursor, value.frames[i].row.parentEndRate)
                    || !readTime(fromPayload, cursor, value.frames[i].pointTime)
                    || !readTime(fromPayload, cursor, value.frames[i].pointJstTime)
                    || !readString(fromPayload, cursor, value.frames[i].movementTooltip)
                    || !readString(fromPayload, cursor, value.frames[i].jpyPipsText)
                    || !readString(fromPayload, cursor, value.frames[i].jpyPipsTooltip)
                    || !readInt(fromPayload, cursor, value.frames[i].extraCount)
                    || value.frames[i].extraCount < 0 || value.frames[i].extraCount > 8) {
                return false;
            }

            for (int j = 0; j < value.frames[i].extraCount; j++) {
                if (!readString(fromPayload, cursor, value.frames[i].extraLabels[j])) {
                    return false;
                }
            }

            for (int j = 0; j < value.frames[i].extraCount; j++) {
                if (!readString(fromPayload, cursor, value.frames[i].extraValues[j])) {
                    return false;
                }
            }

            for (int j = 0; j < value.frames[i].extraCount; j++) {
                if (!readColor(fromPayload, cursor, value.frames[i].extraColors[j])) {
                    return false;
                }
            }
        }

        if (!readBool(fromPayload, cursor, value.strength.enabled)
                || !readString(fromPayload, cursor, value.strength.title)
                || !readString(fromPayload, cursor, value.strength.tooltip)
                || !readString(fromPayload, cursor, value.strength.status)
                || !readString(fromPayload, cursor, value.strength.baseCurrency)
                || !readString(fromPayload, cursor, value.strength.quoteCurrency)
                || !readBool(fromPayload, cursor, value.strength.longMedium.valid)
                || !readBool(fromPayload, cursor, value.strength.longMedium.comparable)
                || !readInt(fromPayload, cursor, value.strength.longMedium.baseRank)
                || !readInt(fromPayload, cursor, value.strength.longMedium.quoteRank)
                || !readInt(fromPayload, cursor, value.strength.longMedium.gap)
                || !readInt(fromPayload, cursor, value.strength.longMedium.delta)
                || !readBool(fromPayload, cursor, value.strength.mediumShort.valid)
                || !readBool(fromPayload, cursor, value.strength.mediumShort.comparable)
                || !readInt(fromPayload, cursor, value.strength.mediumShort.baseRank)
                || !readInt(fromPayload, cursor, value.strength.mediumShort.quoteRank)
                || !readInt(fromPayload, cursor, value.strength.mediumShort.gap)
                || !readInt(fromPayload, cursor, value.strength.mediumShort.delta)
                || !readColor(fromPayload, cursor, value.palette.upColor)
                || !readColor(fromPayload, cursor, value.palette.downColor)
                || !readColor(fromPayload, cursor, value.palette.unconfirmedUpColor)
                || !readColor(fromPayload, cursor, value.palette.unconfirmedDownColor)
                || !readColor(fromPayload, cursor, value.palette.addedColor)
                || !readColor(fromPayload, cursor, value.palette.unknownColor)
                || !readColor(fromPayload, cursor, value.palette.neutralColor)
                || !readColor(fromPayload, cursor, value.palette.movementActiveColor)
                || !readColor(fromPayload, cursor, value.palette.waveUpColor)
                || !readColor(fromPayload, cursor, value.palette.waveDownColor)) {
            return false;
        }

        if (cursor != StringLen(fromPayload) || value.rowCount <= 0) {
            return false;
        }

        fromData = value;

        return true;
    }

private:
    /**
     * 文字数と内容を追加する。
     */
    static void put(string &fromPayload, const string fromValue) {
        fromPayload += IntegerToString(StringLen(fromValue)) + ":" + fromValue;
    }

    /**
     * 残り文字数を検証して一項目を読み込む。
     */
    static bool readString(const string fromPayload, int &fromCursor, string &fromValue) {
        int separator = StringFind(fromPayload, ":", fromCursor);
        if (separator < fromCursor || separator - fromCursor > 7) {
            return false;
        }

        string lengthText = StringSubstr(fromPayload, fromCursor, separator - fromCursor);
        long length = StringToInteger(lengthText);
        if (length < 0 || IntegerToString(length) != lengthText
                || length > StringLen(fromPayload) - separator - 1) {
            return false;
        }

        fromValue = StringSubstr(fromPayload, separator + 1, (int)length);
        fromCursor = separator + 1 + (int)length;

        return true;
    }

    /**
     * 符号付き整数の表記と値の整合性を検証する。
     */
    static bool readLong(const string fromPayload, int &fromCursor, long &fromValue) {
        string text;
        if (!readString(fromPayload, fromCursor, text)) {
            return false;
        }

        fromValue = StringToInteger(text);

        return IntegerToString(fromValue) == text;
    }

    /**
     * intの範囲を確認して復元する。
     */
    static bool readInt(const string fromPayload, int &fromCursor, int &fromValue) {
        long value;
        if (!readLong(fromPayload, fromCursor, value) || (value < -2147483648 || value > 2147483647)) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

    /**
     * datetimeの範囲を確認して復元する。
     */
    static bool readTime(const string fromPayload, int &fromCursor, datetime &fromValue) {
        long value;
        if (!readLong(fromPayload, fromCursor, value) || (value < 0)) {
            return false;
        }

        fromValue = (datetime)value;

        return true;
    }

    /**
     * colorの範囲を確認して復元する。
     */
    static bool readColor(const string fromPayload, int &fromCursor, color &fromValue) {
        long value;
        if (!readLong(fromPayload, fromCursor, value) || (value < -1 || value > 4294967295)) {
            return false;
        }

        fromValue = (color)value;

        return true;
    }

    /**
     * boolの範囲を確認して復元する。
     */
    static bool readBool(const string fromPayload, int &fromCursor, bool &fromValue) {
        long value;
        if (!readLong(fromPayload, fromCursor, value) || (value != 0 && value != 1)) {
            return false;
        }

        fromValue = (bool)value;

        return true;
    }

    /**
     * V1の固定小数点表記（小数部16桁）と有限値を確認する。
     * doubleへ変換すると末尾が丸められるため、書式は変換前の文字列で検証する。
     */
    static bool readDouble(const string fromPayload, int &fromCursor, double &fromValue) {
        string text;
        if (!readString(fromPayload, fromCursor, text)) {
            return false;
        }

        int length = StringLen(text);
        if (length < 18 || length > 327) {
            return false;
        }

        int first = 0;
        if (StringGetCharacter(text, 0) == '-') {
            first = 1;
        }

        // 整数部は1～309桁。0以外は先頭のゼロを許可しない。
        int point = length - 17;
        if (point <= first || point - first > 309 || StringGetCharacter(text, point) != '.'
                || (point - first > 1 && StringGetCharacter(text, first) == '0')) {
            return false;
        }

        bool nonzero = false;
        for (int i = first; i < length; i++) {
            if (i == point) {
                continue;
            }

            int digit = StringGetCharacter(text, i);
            if (digit < '0' || digit > '9') {
                return false;
            }

            if (digit != '0') {
                nonzero = true;
            }
        }

        double value = StringToDouble(text);
        if (!MathIsValidNumber(value) || (value == 0.0 && nonzero)) {
            return false;
        }

        fromValue = value;

        return true;
    }
};

#endif // MSTNG_CORRECTION_PANEL_CODEC_MQH
