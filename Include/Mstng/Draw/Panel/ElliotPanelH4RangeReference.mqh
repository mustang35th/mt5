//+------------------------------------------------------------------+
//|                                  ElliotPanelH4RangeReference.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH

#include <Mstng\Draw\Panel\ElliotPanelRangeReference.mqh>

/**
 * H4の参考値表示を共通の親波統計へ委譲する。
 */
class ElliotPanelH4RangeReference {
public:
    /**
     * メールで使うH4の参考P50と符号付きの差を組み立てる。
     */
    static void fill(const ElliotTableRowData &fromRow, ElliotWaveStatistics &fromStatistics,
            const string fromSource, string &fromLabels[], string &fromTooltip) {
        ElliotPanelRangeReference::fill(fromRow, fromStatistics, PERIOD_H4, fromSource, fromLabels, fromTooltip);
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH
