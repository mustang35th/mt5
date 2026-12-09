//+------------------------------------------------------------------+
//|                             ElliotPanelH1RangeWarningAdapter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_H1_RANGE_WARNING_ADAPTER_MQH
#define MSTNG_ELLIOT_PANEL_H1_RANGE_WARNING_ADAPTER_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Draw\ElliotPanelData.mqh>

/**
 * 注意の取得元を明記し、H1の値幅セルと詳細へ同じ判定結果を渡す。
 */
class ElliotPanelH1RangeWarningAdapter {
public:
    /**
     * 保存は記録済み判定、現在は今回の分析を使用する。比較用の元分析へ採用値の色を付けない。
     */
    static void apply(const H1RangeWarning &fromWarning, const bool fromSaved,
            const bool fromOriginalComparison, ElliotPanelData &fromData) {
        string source = "現在分析 / ";
        if (fromSaved) {
            source = "保存時・採用分析 / ";
        }

        string text = source + fromWarning.text();
        string summary = text;
        int lineEnd = StringFind(summary, "\n");
        if (lineEnd >= 0) {
            summary = StringSubstr(summary, 0, lineEnd);
        }

        if (fromWarning.status == "WARN" || fromWarning.status == "UNKNOWN") {
            if (fromData.status != "") {
                fromData.status += " / ";
            }

            fromData.status += summary;
        }

        for (int i = 0; i < fromData.rowCount; i++) {
            if (fromData.frames[i].timeFrame != PERIOD_H1) {
                continue;
            }

            // 親区間の注意で、区間の異なる最新ポイント値幅・JPY換算セルを着色しない。
            fromData.frames[i].row.rangeWarning = fromWarning.status == "WARN" && !fromOriginalComparison
                && fromWarning.mode == H1_RANGE_WARNING_FIXED_JPY;
            fromData.frames[i].row.rangeWarningText = text;
            fromData.frames[i].jpyPipsTooltip += "\n" + text;
            int index = fromData.frames[i].extraCount;
            if (index < 8) {
                fromData.frames[i].extraLabels[index] = "H1値幅注意";
                fromData.frames[i].extraValues[index] = summary;
                fromData.frames[i].extraColors[index] = clrSilver;
                if (fromWarning.status == "WARN") {
                    fromData.frames[i].extraColors[index] = clrYellow;
                }

                fromData.frames[i].extraCount++;
            }
        }
    }
};

#endif
