//+------------------------------------------------------------------+
//|                                           ElliotPanelContent.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_CONTENT_MQH
#define MSTNG_ELLIOT_PANEL_CONTENT_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPeriodData.mqh>

/**
 * 表示に渡された値を比較する。足時刻だけでは補正や換算レートの変更を検出できない。
 */
class ElliotPanelContent {
public:
    /**
     * 比較の可否、対象足、補正前後の表示を照合する。
     */
    static bool sameComparison(const ElliotPanelComparisonData &fromLeft, const ElliotPanelComparisonData &fromRight) {
        return fromLeft.available == fromRight.available && fromLeft.symbolName == fromRight.symbolName
            && fromLeft.timeFrame == fromRight.timeFrame && fromLeft.barTime == fromRight.barTime
            && fromLeft.reason == fromRight.reason && fromLeft.correctionTimeFrame == fromRight.correctionTimeFrame
            && fromLeft.secondCorrectionTimeFrame == fromRight.secondCorrectionTimeFrame
            && fromLeft.chartLabel == fromRight.chartLabel
            && (!fromLeft.available || (sameBody(fromLeft.original, fromRight.original)
                && sameBody(fromLeft.corrected, fromRight.corrected)
                && fromLeft.original.headerTime == fromRight.original.headerTime
                && fromLeft.corrected.headerTime == fromRight.corrected.headerTime
                && fromLeft.original.metadata == fromRight.original.metadata
                && fromLeft.corrected.metadata == fromRight.corrected.metadata));
    }

    /**
     * 日時とメタデータを除いた表示項目を照合する。
     */
    static bool sameBody(const ElliotPanelData &fromLeft, const ElliotPanelData &fromRight) {
        if (fromLeft.rowCount != fromRight.rowCount || fromLeft.rowCount < 0 || fromLeft.rowCount > 8) {
            return false;
        }

        for (int i = 0; i < fromLeft.rowCount; i++) {
            if (!sameFrame(fromLeft.frames[i], fromRight.frames[i])) {
                return false;
            }
        }

        return fromLeft.title == fromRight.title && fromLeft.allowLive == fromRight.allowLive
            && fromLeft.alternateLabel == fromRight.alternateLabel && fromLeft.symbolName == fromRight.symbolName
            && fromLeft.sourceTimeFrame == fromRight.sourceTimeFrame
            && fromLeft.observationPeriod == fromRight.observationPeriod && fromLeft.hint == fromRight.hint
            && fromLeft.status == fromRight.status && fromLeft.digits == fromRight.digits
            && fromLeft.showParentWave == fromRight.showParentWave
            && fromLeft.h1RangeTargetText == fromRight.h1RangeTargetText
            && fromLeft.h1RangeValueText == fromRight.h1RangeValueText
            && fromLeft.h1RangeThresholdText == fromRight.h1RangeThresholdText
            && fromLeft.h1RangeRemainingText == fromRight.h1RangeRemainingText
            && fromLeft.h1RangeRemainingTooltip == fromRight.h1RangeRemainingTooltip
            && fromLeft.h1RangeRemainingColor == fromRight.h1RangeRemainingColor
            && fromLeft.savedTime == fromRight.savedTime && fromLeft.savedAlertId == fromRight.savedAlertId
            && fromLeft.canPrevious == fromRight.canPrevious && fromLeft.canNext == fromRight.canNext
            && sameStrength(fromLeft.strength, fromRight.strength)
            && samePalette(fromLeft.palette, fromRight.palette);
    }

    /**
     * 補正切替で色やツールチップを変える対象行は、値が同じでも描き直す。
     */
    static bool sameUnaffectedRow(const ElliotPanelComparisonData &fromPair, const int fromIndex) {
        if (!fromPair.available || fromIndex >= fromPair.original.rowCount || fromIndex >= fromPair.corrected.rowCount
                || fromPair.original.digits != fromPair.corrected.digits
                || fromPair.original.sourceTimeFrame != fromPair.corrected.sourceTimeFrame
                || fromPair.original.symbolName != fromPair.corrected.symbolName
                || fromPair.isCorrectionTarget(fromPair.original.frames[fromIndex].timeFrame)) {
            return false;
        }

        return samePalette(fromPair.original.palette, fromPair.corrected.palette)
            && sameFrame(fromPair.original.frames[fromIndex], fromPair.corrected.frames[fromIndex]);
    }

    /**
     * 一覧の配色と桁数が同じ場合に限り、詳細欄と独立して表示行だけを照合する。
     */
    static bool sameTableRow(const ElliotPanelFrame &fromLeft, const ElliotPanelFrame &fromRight) {
        return fromLeft.timeFrame == fromRight.timeFrame && fromLeft.movementTooltip == fromRight.movementTooltip
            && fromLeft.jpyPipsText == fromRight.jpyPipsText && fromLeft.jpyPipsTooltip == fromRight.jpyPipsTooltip
            && sameRow(fromLeft.row, fromRight.row);
    }

    /**
     * 前回描画した表と配色が一致するか確認する。
     */
    static bool matchesPalette(const ElliotTablePalette &fromLeft, const ElliotTablePalette &fromRight) {
        return samePalette(fromLeft, fromRight);
    }

private:
    /**
     * 時間足ごとの行と詳細欄を照合する。
     */
    static bool sameFrame(const ElliotPanelFrame &fromLeft, const ElliotPanelFrame &fromRight) {
        if (fromLeft.extraCount != fromRight.extraCount || fromLeft.extraCount < 0 || fromLeft.extraCount > 8) {
            return false;
        }

        for (int i = 0; i < fromLeft.extraCount; i++) {
            if (fromLeft.extraLabels[i] != fromRight.extraLabels[i] || fromLeft.extraValues[i] != fromRight.extraValues[i]
                    || fromLeft.extraColors[i] != fromRight.extraColors[i]) {
                return false;
            }
        }

        return fromLeft.timeFrame == fromRight.timeFrame && fromLeft.pointTime == fromRight.pointTime
            && fromLeft.pointJstTime == fromRight.pointJstTime
            && fromLeft.movementTooltip == fromRight.movementTooltip
            && fromLeft.jpyPipsText == fromRight.jpyPipsText && fromLeft.jpyPipsTooltip == fromRight.jpyPipsTooltip
            && sameRow(fromLeft.row, fromRight.row);
    }

    /**
     * 通貨強弱の表示と期間別の値を照合する。
     */
    static bool sameStrength(const ElliotPanelStrength &fromLeft, const ElliotPanelStrength &fromRight) {
        return fromLeft.enabled == fromRight.enabled && fromLeft.title == fromRight.title
            && fromLeft.tooltip == fromRight.tooltip && fromLeft.status == fromRight.status
            && fromLeft.baseCurrency == fromRight.baseCurrency && fromLeft.quoteCurrency == fromRight.quoteCurrency
            && samePeriod(fromLeft.longMedium, fromRight.longMedium)
            && samePeriod(fromLeft.mediumShort, fromRight.mediumShort);
    }

    /**
     * 順位と順位差を照合する。
     */
    static bool samePeriod(const CurrencyStrengthPeriodData &fromLeft, const CurrencyStrengthPeriodData &fromRight) {
        return fromLeft.valid == fromRight.valid && fromLeft.comparable == fromRight.comparable
            && fromLeft.baseRank == fromRight.baseRank && fromLeft.quoteRank == fromRight.quoteRank
            && fromLeft.gap == fromRight.gap && fromLeft.delta == fromRight.delta;
    }

    /**
     * 文字色を照合する。
     */
    static bool samePalette(const ElliotTablePalette &fromLeft, const ElliotTablePalette &fromRight) {
        return fromLeft.upColor == fromRight.upColor && fromLeft.downColor == fromRight.downColor
            && fromLeft.unconfirmedUpColor == fromRight.unconfirmedUpColor
            && fromLeft.unconfirmedDownColor == fromRight.unconfirmedDownColor
            && fromLeft.addedColor == fromRight.addedColor && fromLeft.unknownColor == fromRight.unknownColor
            && fromLeft.neutralColor == fromRight.neutralColor
            && fromLeft.movementActiveColor == fromRight.movementActiveColor
            && fromLeft.waveUpColor == fromRight.waveUpColor && fromLeft.waveDownColor == fromRight.waveDownColor;
    }

    /**
     * 波動、親波動、指標、注意表示を照合する。
     */
    static bool sameRow(const ElliotTableRowData &fromLeft, const ElliotTableRowData &fromRight) {
        return fromLeft.timeFrameLabel == fromRight.timeFrameLabel && fromLeft.hasData == fromRight.hasData
            && fromLeft.mainWave == fromRight.mainWave && fromLeft.subWave == fromRight.subWave
            && fromLeft.subWaveIndex == fromRight.subWaveIndex
            && fromLeft.parentRangeWarningText == fromRight.parentRangeWarningText
            && fromLeft.subWaveWarningText == fromRight.subWaveWarningText
            && fromLeft.originalWave == fromRight.originalWave && fromLeft.isUptrend == fromRight.isUptrend
            && fromLeft.isBuy == fromRight.isBuy && fromLeft.isConfirmed == fromRight.isConfirmed
            && fromLeft.isAdded == fromRight.isAdded && fromLeft.isEma200Buy == fromRight.isEma200Buy
            && fromLeft.isEma200Sell == fromRight.isEma200Sell
            && fromLeft.isPriceMovementValid == fromRight.isPriceMovementValid
            && fromLeft.priceMovementLevel == fromRight.priceMovementLevel
            && fromLeft.priceMovementActivityRatio == fromRight.priceMovementActivityRatio
            && fromLeft.hasPriceMovementActivityRatio == fromRight.hasPriceMovementActivityRatio
            && fromLeft.gmmaTrendCount == fromRight.gmmaTrendCount
            && fromLeft.hasGmmaTrendCount == fromRight.hasGmmaTrendCount
            && fromLeft.gmmaCrossCount == fromRight.gmmaCrossCount
            && fromLeft.hasGmmaCrossCount == fromRight.hasGmmaCrossCount
            && fromLeft.originalWaveIndex == fromRight.originalWaveIndex
            && fromLeft.previousMotiveSubElliotIndex == fromRight.previousMotiveSubElliotIndex
            && fromLeft.pointPipsDiff == fromRight.pointPipsDiff
            && fromLeft.hasPointPipsDiff == fromRight.hasPointPipsDiff
            && fromLeft.rangeWarning == fromRight.rangeWarning
            && fromLeft.rangeWarningText == fromRight.rangeWarningText
            && fromLeft.pointFibonacciPercent == fromRight.pointFibonacciPercent
            && fromLeft.hasPointFibonacciPercent == fromRight.hasPointFibonacciPercent
            && fromLeft.pointFibonacciExpansionPercent == fromRight.pointFibonacciExpansionPercent
            && fromLeft.hasPointFibonacciExpansionPercent == fromRight.hasPointFibonacciExpansionPercent
            && fromLeft.pointRate == fromRight.pointRate && fromLeft.hasPointRate == fromRight.hasPointRate
            && fromLeft.hasParentWave == fromRight.hasParentWave
            && fromLeft.parentInfoStatus == fromRight.parentInfoStatus
            && fromLeft.parentWaveIndex == fromRight.parentWaveIndex
            && fromLeft.parentWaveLabel == fromRight.parentWaveLabel
            && fromLeft.parentIsUptrend == fromRight.parentIsUptrend
            && fromLeft.parentPipsDiff == fromRight.parentPipsDiff
            && fromLeft.hasParentRatio == fromRight.hasParentRatio && fromLeft.parentRatio == fromRight.parentRatio
            && fromLeft.parentStartTime == fromRight.parentStartTime
            && fromLeft.parentEndTime == fromRight.parentEndTime
            && fromLeft.parentStartRate == fromRight.parentStartRate
            && fromLeft.parentEndRate == fromRight.parentEndRate;
    }
};

#endif
