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

    /**
     * H1用の注意文。表示中のH4親区間を同じ銘柄・親波番号の全期間参考P50と比較する。
     * 統計や保存値がない場合は注意を出さず、売買判定には使用しない。
     */
    static string warningText(const ElliotTableRowData &fromRow, ElliotWaveStatistics &fromStatistics) {
        if (!fromRow.hasParentWave || !MathIsValidNumber(fromRow.parentPipsDiff)
                || fromRow.parentPipsDiff == EMPTY_VALUE || fromRow.parentPipsDiff <= 0.0
                || (fromRow.parentWaveIndex != 1 && fromRow.parentWaveIndex != 3 && fromRow.parentWaveIndex != 5)
                || fromStatistics.getStatus() != "") {
            return "";
        }

        string wave = IntegerToString(fromRow.parentWaveIndex);
        string median = fromStatistics.getCell(true, -1, wave, 1);
        if (StringToInteger(fromStatistics.getCell(true, -1, wave, 0)) <= 0 || median == "—" || median == "") {
            return "";
        }

        double reference = StringToDouble(median);
        if (!MathIsValidNumber(reference) || reference <= 0.0 || fromRow.parentPipsDiff + 0.000000001 < reference) {
            return "";
        }

        return "H4値幅注意：親" + wave + " " + DoubleToString(fromRow.parentPipsDiff, 1)
            + "p ≧ 参考P50 " + median + "p\n全期間 / EXCLUDE / 通常pips\nH4値幅によるENTRY制限なし";
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH
