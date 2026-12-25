//+------------------------------------------------------------------+
//|                                             MarkerProjection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MARKER_PROJECTION_MQH
#define MSTNG_MARKER_PROJECTION_MQH

/**
 * 保存マーカー1点の座標を再利用した経路、または再利用できなかった理由。
 * 価格の欠測は座標照合前の除外として区別する。
 */
enum MarkerPositionResult {
    markerHitDirect,
    markerHitOverlap,
    markerHitScroll,
    markerHitAdvance,
    markerHitRefresh,
    markerMissCold,
    markerMissSeries,
    markerMissShape,
    markerMissVerify,
    markerMissTime,
    markerMissLow,
    markerMissView,
    markerMissStorage,
    markerNoPrice,
    markerPositionResultCount
};

/**
 * 変換に成功した基準点。表示範囲判定と上下位置補正を行う前の座標を保持する。
 */
struct MarkerProjection {
    /** チャート足の開始時刻。0は未取得。 */
    datetime barTime;

    /** 座標変換に使用した安値。 */
    double low;

    /** 横座標。 */
    int positionX;

    /** 縦座標。 */
    int positionY;
};

#endif // MSTNG_MARKER_PROJECTION_MQH
