//+------------------------------------------------------------------+
//|                                  ElliotPanelH4RangeReference.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * 表示中のH4親区間と全期間P50の差をパネル・メール共通で組み立てる。
 * 売買条件・注意判定・保存閾値は変更せず、未取得の親情報を補完しない。
 */
class ElliotPanelH4RangeReference {
public:
    /**
     * 親1・3・5の同じ番号の中央値と比較する。差は伸び代の予測ではない。
     */
    static void fill(const ElliotTableRowData &fromRow, ElliotWaveStatistics &fromStatistics,
            const string fromSource, string &fromLabels[], string &fromTooltip) {
        ArrayResize(fromLabels, 4);
        fromLabels[0] = fromSource + " H4";
        fromLabels[1] = "値幅 —";
        fromLabels[2] = "参考P50 —";
        fromLabels[3] = "P50差 —";
        fromTooltip = "表示中のH4親区間 / EXCLUDE / 通常pips\n全期間の参考P50 − 表示値幅。予測・売買閾値ではありません。\n保存表示も保存当時までの統計ではありません。";
        if (!fromRow.hasParentWave || !MathIsValidNumber(fromRow.parentPipsDiff)
                || fromRow.parentPipsDiff < 0.0 || fromRow.parentPipsDiff == EMPTY_VALUE) {
            return;
        }

        fromLabels[0] += "親" + IntegerToString(fromRow.parentWaveIndex);
        fromLabels[1] = "値幅 " + DoubleToString(fromRow.parentPipsDiff, 1) + "p";
        if (fromRow.parentWaveIndex != 1 && fromRow.parentWaveIndex != 3 && fromRow.parentWaveIndex != 5) {
            fromLabels[3] = "比較対象外";

            return;
        }

        string wave = IntegerToString(fromRow.parentWaveIndex);
        string count = fromStatistics.getCell(true, -1, wave, 0);
        string median = fromStatistics.getCell(true, -1, wave, 1);
        if (fromStatistics.getStatus() != "" || StringToInteger(count) <= 0 || median == "—") {
            return;
        }

        double reference = StringToDouble(median);
        if (!MathIsValidNumber(reference) || reference <= 0.0) {
            return;
        }

        fromLabels[2] = "参考P50 " + median + "p";
        double difference = reference - fromRow.parentPipsDiff;
        string sign = "";
        if (difference > 0.0) {
            sign = "+";
        }

        fromLabels[3] = "P50差 " + sign + DoubleToString(difference, 1) + "p";
        fromTooltip = "表示中のH4親区間 / 件数 " + count + " / EXCLUDE\n"
            + "参考P50 − 値幅 = " + median + " − " + DoubleToString(fromRow.parentPipsDiff, 1)
            + " = " + sign + DoubleToString(difference, 1) + "p（表示精度）"
            + "\n全期間参考値との差。予測・売買閾値ではありません。保存当時までの統計ではありません。";
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_H4_RANGE_REFERENCE_MQH
