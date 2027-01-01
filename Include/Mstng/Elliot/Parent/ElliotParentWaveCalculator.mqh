//+------------------------------------------------------------------+
//|                                   ElliotParentWaveCalculator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_WAVE_CALCULATOR_MQH
#define MSTNG_ELLIOT_PARENT_WAVE_CALCULATOR_MQH

#include <Mstng\Elliot\Parent\ElliotParentWaveData.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWavePolicy.mqh>
#include <Mstng\Elliot\Wave.mqh>

/**
 * 同じ主波番号のポイント群を一つの親区間として、パネル・チャートの親情報を作る。
 * 最終結果で破棄される再カウント作業列に依存せず、分析結果は変更しない。
 */
class ElliotParentWaveCalculator {
public:
    /**
     * 最新点の親区間と比較元の親区間から、値幅とF/FEを取得する。
     * 親1は比率対象外。基準区間の欠落・ゼロ幅は未取得として保持する。
     */
    static void fill(Wave *fromWave, ElliotParentWaveData &fromRow) {
        int endPosition = -1;
        if (fromWave != NULL) {
            endPosition = fromWave.zigZagPointList.Total() - 1;
        }

        fillAt(fromWave, endPosition, fromRow);
    }

    /**
     * 指定した終点までの親区間を取得する。後続ポイントの値は参照しない。
     *
     * @param fromWave 分析済みのWave
     * @param fromEndPosition 親区間の終点位置
     * @param fromRow 親情報の反映先
     * @param fromAllowAddedEnd M5観測とその補正の保存時に、同一足内の末尾の追加点を許可する。
     */
    static void fillAt(Wave *fromWave, const int fromEndPosition, ElliotParentWaveData &fromRow,
            const bool fromAllowAddedEnd = false) {
        ZeroMemory(fromRow);
        fromRow.parentIsUptrend = -1;
        fromRow.hasParentWave = false;
        fromRow.hasParentRatio = false;
        fromRow.parentWaveIndex = -1;
        if (fromWave == NULL || fromEndPosition < 1
                || fromEndPosition >= fromWave.zigZagPointList.Total()) {
            return;
        }

        double pointSize = RateUtil::getPoint(fromWave.marketContext);
        if (pointSize <= 0.0 || !MathIsValidNumber(pointSize)) {
            return;
        }

        int endPosition = fromEndPosition;
        ZigZagPoint *endPoint = fromWave.zigZagPointList.At(endPosition);
        if (!validPoint(endPoint) || endPoint.elliotIndex < 1) {
            return;
        }

        // 同一足の高値・安値が同じ親波に属する場合だけ、直前点から始点を探す。
        // 値幅の終点は追加点のままとし、親波の境界や比較元の時刻順は緩和しない。
        int searchPosition = endPosition;
        if (fromAllowAddedEnd && endPoint.isAddedPoint && endPosition == fromWave.zigZagPointList.Total() - 1) {
            ZigZagPoint *previous = fromWave.zigZagPointList.At(endPosition - 1);
            if (validPoint(previous) && !previous.isAddedPoint && previous.barTime == endPoint.barTime
                    && previous.elliotIndex == endPoint.elliotIndex && previous.isPeak != endPoint.isPeak
                    && ((endPoint.isPeak && endPoint.rate > previous.rate)
                        || (!endPoint.isPeak && endPoint.rate < previous.rate))) {
                searchPosition--;
            }
        }

        int startPosition = previousBoundary(fromWave, searchPosition, endPoint.elliotIndex);
        if (startPosition < 0) {
            return;
        }

        ZigZagPoint *startPoint = fromWave.zigZagPointList.At(startPosition);
        fromRow.hasParentWave = true;
        fromRow.parentWaveIndex = endPoint.elliotIndex;
        fromRow.parentWaveLabel = endPoint.elliotLabel;
        fromRow.parentIsUptrend = -1;
        if (endPoint.rate > startPoint.rate) {
            fromRow.parentIsUptrend = 1;
        } else if (endPoint.rate < startPoint.rate) {
            fromRow.parentIsUptrend = 0;
        }

        fromRow.parentStartTime = startPoint.barTime;
        fromRow.parentEndTime = endPoint.barTime;
        fromRow.parentStartRate = startPoint.rate;
        fromRow.parentEndRate = endPoint.rate;
        fromRow.parentPipsDiff = RateUtil::getDiffPips(startPoint.rate, endPoint.rate, fromWave.marketContext);

        int offset = ElliotParentWavePolicy::referenceOffset(endPoint.elliotIndex);
        if (offset == 0) {
            return;
        }

        // Fは直前の親区間、FEは二つ前の親区間を比較元にする。
        int referenceEndPosition = startPosition;
        int referenceIndex = endPoint.elliotIndex - 1;
        if (offset == 2) {
            referenceEndPosition = previousBoundary(fromWave, startPosition, referenceIndex);
            referenceIndex--;
        }

        int referenceStartPosition = previousBoundary(fromWave, referenceEndPosition, referenceIndex);
        if (referenceStartPosition < 0) {
            return;
        }

        ZigZagPoint *referenceStart = fromWave.zigZagPointList.At(referenceStartPosition);
        ZigZagPoint *referenceEnd = fromWave.zigZagPointList.At(referenceEndPosition);
        double referencePips = RateUtil::getDiffPips(referenceStart.rate, referenceEnd.rate, fromWave.marketContext);
        if (referencePips <= 0.0 || !MathIsValidNumber(referencePips)) {
            return;
        }

        fromRow.parentRatio = fromRow.parentPipsDiff / referencePips * 100.0;
        fromRow.hasParentRatio = MathIsValidNumber(fromRow.parentRatio);
    }

private:
    /**
     * 価格と時刻のあるポイントだけを使用する。
     */
    static bool validPoint(ZigZagPoint *fromPoint) {
        return fromPoint != NULL && fromPoint.barTime > 0
            && MathIsValidNumber(fromPoint.rate) && fromPoint.rate > 0.0;
    }

    /**
     * 同じ主波番号の連続区間を遡り、直前の主波終点を返す。
     * 番号の飛び・時刻逆転・未設定点を越えて別区間を代用しない。
     */
    static int previousBoundary(Wave *fromWave, const int fromEndPosition, const int fromWaveIndex) {
        if (fromEndPosition <= 0 || fromWaveIndex < 1) {
            return -1;
        }

        ZigZagPoint *endPoint = fromWave.zigZagPointList.At(fromEndPosition);
        if (!validPoint(endPoint) || endPoint.elliotIndex != fromWaveIndex) {
            return -1;
        }

        datetime nextTime = endPoint.barTime;
        for (int i = fromEndPosition - 1; i >= 0; i--) {
            ZigZagPoint *point = fromWave.zigZagPointList.At(i);
            if (!validPoint(point) || point.barTime >= nextTime) {
                return -1;
            }

            if (point.elliotIndex == fromWaveIndex - 1) {
                return i;
            }

            if (point.elliotIndex != fromWaveIndex) {
                return -1;
            }

            nextTime = point.barTime;
        }

        return -1;
    }
};

#endif // MSTNG_ELLIOT_PARENT_WAVE_CALCULATOR_MQH
