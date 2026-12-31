//+------------------------------------------------------------------+
//|                                  ElliotTableTooltipFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TABLE_TOOLTIP_FORMATTER_MQH
#define MSTNG_ELLIOT_TABLE_TOOLTIP_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableLayout.mqh>

/**
 * 通常列と分割した波動列のツールチップを組み立てる。
 * 説明と対になる表示文字・注意色も同じ順序で反映する。
 */
class ElliotTableTooltipFormatter {
public:
    /**
     * 通常列は省略前の値を使い、波動の連結表示には親波・円換算・注意を加える。
     */
    static string columnTooltipText(const ElliotTableRowData &fromRow, const int fromDigits,
            const ElliotTableLayout &fromLayout, const int fromColumn, string &text, color &textColor) {
        string tooltip = fromLayout.tooltips[fromColumn];
        if (tooltip == "" && fromLayout.clipText) {
            tooltip = shorten(text, 159);
        }

        if (fromColumn != 4) {
            return tooltip;
        }

        if (fromLayout.showParentWave && StringLen(fromRow.subWave) > 0) {
            text = "親 " + ElliotTableFormatter::parentRatioText(fromRow) + " / " + text;
            tooltip = ElliotTableFormatter::parentTooltip(fromRow, fromDigits) + "\n最新点 " + text;
        }
        if (fromLayout.showJpyPips) {
            text += " JPY:" + jpyCellText(fromLayout);
            tooltip = tooltip + "\n" + text + "\n" + fromLayout.jpyPipsTooltip;
        }
        if (StringLen(fromRow.parentRangeWarningText) > 0) {
            textColor = clrYellow;
            tooltip = fromRow.parentRangeWarningText + "\n" + tooltip;
        }
        if (StringLen(fromRow.subWaveWarningText) > 0) {
            textColor = clrOrange;
            tooltip = fromRow.subWaveWarningText + "\n" + tooltip;
        }

        return tooltip;
    }

    /**
     * 分割した波動列の説明と、コンパクト表示・注意時の表示内容を決める。
     */
    static string waveTooltipText(const ElliotTableRowData &fromRow, const int fromDigits,
            const ElliotTableLayout &fromLayout, const int column, const bool fromHeader,
            string &text, color &textColor) {
        string tooltip = ElliotTableFormatter::elliotColumnTooltip(column);
        if (!fromHeader) {
            if (column == ELLIOT_COL_PARENT_FIBONACCI) {
                text = "";
                tooltip = "";
                if (StringLen(fromRow.subWave) > 0) {
                    text = ElliotTableFormatter::parentRatioText(fromRow);
                    tooltip = ElliotTableFormatter::parentTooltip(fromRow, fromDigits);
                }
            } else if (column == ELLIOT_COL_JPY_PIPS) {
                text = jpyCellText(fromLayout);
                tooltip = fromLayout.jpyPipsTooltip;
            } else {
                text = ElliotTableFormatter::elliotCellText(fromRow, column, fromDigits);
                tooltip = ElliotTableFormatter::elliotCellTooltip(fromRow, column, fromDigits);
            }
        }

        if (fromLayout.compactWave && column == ELLIOT_COL_MAIN) {
            if (fromHeader) {
                text = "波動";
                tooltip = "▲ 上昇 / ▼ 下降 / 主波・副次波\n確定は印なし / 未：未確定 / ?：不明 / ★：補完";
            } else {
                text = ElliotTableFormatter::compactWaveText(fromRow);
                tooltip = ElliotTableFormatter::compactWaveTooltip(fromRow, fromDigits);
                if (StringLen(fromRow.subWaveWarningText) > 0) {
                    textColor = clrOrange;
                    tooltip = fromRow.subWaveWarningText + "\n" + tooltip;
                }
            }
        }
        if (!fromHeader && fromLayout.compactWave && column == ELLIOT_COL_PIPS) {
            tooltip += "\n円換算 " + jpyCellText(fromLayout) + "\n" + fromLayout.jpyPipsTooltip;
        }

        if (!fromHeader && column == ELLIOT_COL_PIPS && StringLen(fromRow.subWave) == 0
                && StringLen(fromRow.parentRangeWarningText) > 0) {
            textColor = clrYellow;
            tooltip = fromRow.parentRangeWarningText + "\n" + tooltip;
        }

        if (!fromHeader && column == ELLIOT_COL_SUB && StringLen(fromRow.subWaveWarningText) > 0) {
            textColor = clrOrange;
            tooltip = fromRow.subWaveWarningText;
        }

        if (!fromHeader && (column == ELLIOT_COL_PIPS || column == ELLIOT_COL_JPY_PIPS)
                && fromRow.rangeWarningText != "") {
            tooltip += "\n" + fromRow.rangeWarningText;
            if (fromRow.rangeWarning) {
                textColor = clrYellow;
            }
        }

        return tooltip;
    }

private:
    /**
     * 保存パネルの換算値を一覧用のp表記へ短縮する。欠損記号はそのまま残す。
     */
    static string jpyCellText(const ElliotTableLayout &fromLayout) {
        int suffix = StringFind(fromLayout.jpyPipsText, " pips");
        if (suffix >= 0) {
            return StringSubstr(fromLayout.jpyPipsText, 0, suffix) + "p";
        }

        return fromLayout.jpyPipsText;
    }

    /**
     * ツールチップと幅計測失敗時の文字数上限を適用する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (StringLen(fromText) <= fromLimit) {
            return fromText;
        }

        if (fromLimit <= 1) {
            return "…";
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }
};

#endif // MSTNG_ELLIOT_TABLE_TOOLTIP_FORMATTER_MQH
