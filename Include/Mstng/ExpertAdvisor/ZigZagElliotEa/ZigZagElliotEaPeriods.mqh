//+------------------------------------------------------------------+
//|                                        ZigZagElliotEaPeriods.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_PERIODS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_PERIODS_MQH

/** 引継ぎ配列とController生成で共有する時間足の順序。 */
enum ZigZagElliotEaFrameIndex {
    zigZagEaM5,
    zigZagEaM15,
    zigZagEaH1,
    zigZagEaFrameCount
};

/**
 * 対応時間足と引継ぎ配列の位置を相互に変換する。
 */
class ZigZagElliotEaPeriods {
public:
    /**
     * 未対応の添字では対象足を選択しない。
     */
    static ENUM_TIMEFRAMES periodAt(const int fromIndex) {
        switch (fromIndex) {
            case zigZagEaM5:
                return PERIOD_M5;
            case zigZagEaM15:
                return PERIOD_M15;
            case zigZagEaH1:
                return PERIOD_H1;
        }

        return PERIOD_CURRENT;
    }

    /**
     * 対応しない時間足は-1を返す。
     */
    static int indexOf(const ENUM_TIMEFRAMES fromPeriod) {
        for (int i = 0; i < zigZagEaFrameCount; i++) {
            if (periodAt(i) == fromPeriod) {
                return i;
            }
        }

        return -1;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_PERIODS_MQH
