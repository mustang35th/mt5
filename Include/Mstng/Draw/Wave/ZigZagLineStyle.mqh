//+------------------------------------------------------------------+
//|                                              ZigZagLineStyle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_LINE_STYLE_MQH
#define MSTNG_DRAW_ZIGZAG_LINE_STYLE_MQH

#include <Mstng\Constant\Constant.mqh>

/**
 * 通常チャートと保存履歴で共通のZigZag配色・線幅・主波開始点判定。
 * 保存点や解析結果の座標は変更しない。
 */
class ZigZagLineStyle {
public:
    /**
     * 現在足の詳細線は幅1、上位足は幅3とする。
     */
    static int detailWidth(const bool fromIsHigher) {
        if (fromIsHigher) {
            return 3;
        }

        return 1;
    }

    /**
     * 現在足の主波を幅2で強調する。
     */
    static int mainWidth() { return 2; }

    /**
     * 現在足・上位足と線分の上昇下降から配色を決める。
     */
    static color lineColor(const bool fromIsUptrend, const bool fromIsHigher) {
        if (fromIsUptrend) {
            if (fromIsHigher) {
                return clrBlue;
            }

            return clrDodgerBlue;
        }

        if (fromIsHigher) {
            return clrRed;
        }

        return clrMagenta;
    }

    /**
     * 未分割の主波、または副次波iで終わる線分の始点を主波開始点とする。
     * 削除された主波番号は対象外とする。
     */
    static bool isMainStart(const int fromElliotIndex, const int fromSubElliotIndex) {
        if (fromElliotIndex == Constant::DELETE_FLG) {
            return false;
        }

        return fromSubElliotIndex == 0 || fromSubElliotIndex == 1;
    }
};

#endif
