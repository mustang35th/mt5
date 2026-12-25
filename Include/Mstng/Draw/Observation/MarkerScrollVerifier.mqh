//+------------------------------------------------------------------+
//|                                         MarkerScrollVerifier.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MARKER_SCROLL_VERIFIER_MQH
#define MSTNG_MARKER_SCROLL_VERIFIER_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Observation\MarkerProjection.mqh>

/**
 * 先頭・中央・末尾のマーカーが同じ量だけ横移動したことを確認する。
 */
class MarkerScrollVerifier {
public:
    /**
     * 横移動量を検証し、3点すべての縦座標が維持された場合に限り再利用する。
     */
    bool verify(const long fromChartId, const MarkerProjection &fromPoints[], const int fromCount) {
        return fromCount >= 3 && this.verifyPoint(fromChartId, fromPoints[0], true)
            && this.verifyPoint(fromChartId, fromPoints[fromCount / 2], false)
            && this.verifyPoint(fromChartId, fromPoints[fromCount - 1], false);
    }

    /**
     * 検証した横移動量を返す。
     */
    int getShiftX() {
        return this.shiftX;
    }

private:
    /** 先頭で求めた横移動量。 */
    int shiftX;

    /**
     * 変換失敗・縦座標のずれ・横移動量の不一致があれば全件を実測に戻す。
     */
    bool verifyPoint(const long fromChartId, const MarkerProjection &point, const bool fromFirst) {
        int pointX = 0;
        int pointY = 0;
        if (!DrawSyncTiming::project(fromChartId, 0, point.barTime, point.low, pointX, pointY)
                || pointY != point.positionY || (!fromFirst && pointX - point.positionX != this.shiftX)) {
            return false;
        }

        this.shiftX = pointX - point.positionX;

        return true;
    }
};

#endif // MSTNG_MARKER_SCROLL_VERIFIER_MQH
