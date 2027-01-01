//+------------------------------------------------------------------+
//|                                   CurrencyStrengthRankCanvas.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_CANVAS_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_CANVAS_MQH

#include <Canvas\Canvas.mqh>

/**
 * 順位差背景と順位リボンで使用する描画領域の初期設定。
 * リサイズと破棄は各描画クラスで管理する。
 */
class CurrencyStrengthRankCanvas {
public:
    /**
     * 指定ウィンドウの左端に透過描画用のラベルを作成する。
     */
    static bool create(CCanvas &fromCanvas, const long fromChartId, const string fromName,
            const int fromWindow, const int fromTop, const int fromWidth, const int fromHeight) {
        return fromCanvas.CreateBitmapLabel(fromChartId, fromWindow, fromName,
            0, fromTop, fromWidth, fromHeight, COLOR_FORMAT_ARGB_NORMALIZE);
    }

    /**
     * 左上基準と選択不可の設定を適用する。前後関係は描画用途に合わせる。
     */
    static bool configure(const long fromChartId, const string fromName, const bool fromBack) {
        bool ready = ObjectSetInteger(fromChartId, fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ready = ObjectSetInteger(fromChartId, fromName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER) && ready;
        ready = ObjectSetInteger(fromChartId, fromName, OBJPROP_BACK, fromBack) && ready;
        ready = ObjectSetInteger(fromChartId, fromName, OBJPROP_SELECTABLE, false) && ready;
        ready = ObjectSetInteger(fromChartId, fromName, OBJPROP_HIDDEN, true) && ready;

        return ready;
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_CANVAS_MQH
