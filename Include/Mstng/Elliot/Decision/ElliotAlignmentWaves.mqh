//+------------------------------------------------------------------+
//|                                         ElliotAlignmentWaves.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ALIGNMENT_WAVES_MQH
#define MSTNG_ELLIOT_ALIGNMENT_WAVES_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 方向一致の判定に必要な上位足だけを取得する。参照先は元の分析が所有する。
 */
struct ElliotAlignmentWaves {
    /** H1から比較する場合の1時間足。 */
    Elliot *h1;

    /** H1・H4から比較する場合の4時間足。 */
    Elliot *h4;

    /** 日足。 */
    Elliot *d1;

    /** 週足。 */
    Elliot *w1;

    /** 月足を条件に含む場合の参照。 */
    Elliot *mn1;

    /**
     * H1・H4・D1のいずれかからW1またはMN1まで、下位から順に取得する。
     */
    bool load(ElliotAll *fromAnalysis, const ENUM_TIMEFRAMES fromFirst, const bool fromMonthly) {
        if (fromAnalysis == NULL || (fromFirst != PERIOD_H1 && fromFirst != PERIOD_H4 && fromFirst != PERIOD_D1)) {
            return false;
        }

        this.h1 = NULL;
        this.h4 = NULL;
        this.mn1 = NULL;
        if (fromFirst == PERIOD_H1) {
            this.h1 = fromAnalysis.getElliot(PERIOD_H1);
        }

        if (fromFirst != PERIOD_D1) {
            this.h4 = fromAnalysis.getElliot(PERIOD_H4);
        }

        this.d1 = fromAnalysis.getElliot(PERIOD_D1);
        this.w1 = fromAnalysis.getElliot(PERIOD_W1);
        if (fromMonthly) {
            this.mn1 = fromAnalysis.getElliot(PERIOD_MN1);
        }

        return (fromFirst != PERIOD_H1 || this.h1 != NULL)
            && (fromFirst == PERIOD_D1 || this.h4 != NULL)
            && this.d1 != NULL && this.w1 != NULL && (!fromMonthly || this.mn1 != NULL);
    }
};

#endif // MSTNG_ELLIOT_ALIGNMENT_WAVES_MQH
