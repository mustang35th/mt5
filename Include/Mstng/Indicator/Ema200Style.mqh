//+------------------------------------------------------------------+
//|                                                  Ema200Style.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EMA200_STYLE_MQH
#define MSTNG_EMA200_STYLE_MQH

/**
 * 通常チャートと保存履歴で共用するEMA200の時間足別配色。
 */
class Ema200Style {
public:
    /**
     * 指定時間足の線色を取得する。
     */
    static color getLineColor(const ENUM_TIMEFRAMES fromTimeFrame) {
        switch (fromTimeFrame) {
            case PERIOD_W1:
                return clrSilver;
            case PERIOD_D1:
                return clrRed;
            case PERIOD_H4:
                return clrOrange;
            case PERIOD_H1:
                return clrDodgerBlue;
            case PERIOD_M15:
                return clrLimeGreen;
            case PERIOD_M5:
                return clrMagenta;
            case PERIOD_M1:
                return clrAqua;
        }

        return clrGray;
    }
};

#endif
