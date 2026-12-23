//+------------------------------------------------------------------+
//|                                    ElliotStatisticsTableView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH
#define MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\Table\ElliotStatisticsTableLayout.mqh>

/**
 * 親波と副次波の見出し・セルを描画し、前回と同じ集計対象の説明と値を再利用する。
 */
class ElliotStatisticsTableView {
public:
    /**
     * 親波3行または副次波4行を描画する。集計対象が変わったときだけ値を読み直す。
     */
    void draw(ElliotPanelElements &fromElements, const ElliotStatisticsTableLayout &fromColumns,
            ElliotWaveStatistics &fromStatistics, const bool fromParent, const int fromParentNumber,
            const int fromLeft, const int fromTop, const bool fromChanged) {
        string group = "StatisticsSub";
        if (fromParent) {
            group = "StatisticsMain";
        }

        string waves[] = {"i", "iii", "v", "CHANGED"};
        int count = 4;
        if (fromParent) {
            waves[0] = "1";
            waves[1] = "3";
            waves[2] = "5";
            count = 3;
        }

        this.drawHeader(fromElements, fromColumns, group, fromLeft, fromTop);
        for (int i = 0; i < count; i++) {
            int offset = i * 6;
            if (!fromParent) {
                offset += 18;
            }

            if (fromChanged) {
                this.rowValues[offset] = fromStatistics.getTooltip(fromParent, fromParentNumber, waves[i]);
                for (int k = 1; k < 6; k++) {
                    this.rowValues[offset + k] = fromStatistics.getCell(fromParent, fromParentNumber, waves[i], k - 1);
                }
            }

            this.drawRow(fromElements, fromColumns, group, fromLeft, fromTop, i, offset, waves[i], fromParent);
        }
    }

private:
    /** 親3行と副次4行の各行に説明と5つの集計値を保持する。 */
    string rowValues[42];

    /**
     * 統計項目とパーセンタイルの説明を配置する。
     */
    void drawHeader(ElliotPanelElements &fromElements, const ElliotStatisticsTableLayout &fromColumns,
            const string fromGroup, const int fromLeft, const int fromTop) {
        string labels[] = {"波動", "件数", "中央値", "平均", "P75", "P90"};

        // 隣接セルの境界を1px重ね、外枠・縦罫線・横罫線の太さを揃える。
        for (int i = 0; i < 6; i++) {
            if (!fromColumns.isColumnVisible(i)) {
                continue;
            }

            int left = fromLeft + fromColumns.left(i);
            int width = fromColumns.width(i);
            string tooltip = labels[i];
            if (i == 2) {
                tooltip = "中央値（P50）：集計した値幅の50％がこの値以下になる境目。";
            } else if (i == 4) {
                tooltip = "P75：集計した値幅の75％がこの値以下になる境目。波動が終了する確率ではありません。";
            } else if (i == 5) {
                tooltip = "P90：集計した値幅の90％がこの値以下になる境目。波動が終了する確率ではありません。";
            }

            fromElements.drawBackground(fromGroup + "Header" + IntegerToString(i) + "Background",
                left, fromTop, width + 1, 37, C'45,53,66', 31, tooltip);
            int textTop = fromTop + 11;
            if (i == 2) {
                textTop = fromTop + 3;
                fromElements.drawText(fromGroup + "MedianPercentile", "（P50）", left + 4, fromTop + 19,
                    width - 8, 9, clrWhiteSmoke, tooltip, 1);
            }

            fromElements.drawText(fromGroup + "Header" + IntegerToString(i), labels[i], left + 4, textTop,
                width - 8, 9, clrWhiteSmoke, tooltip, 1);
        }
    }

    /**
     * 波動名は左揃え、値は右揃えで表示し、省略列はツールチップに残す。
     */
    void drawRow(ElliotPanelElements &fromElements, const ElliotStatisticsTableLayout &fromColumns,
            const string fromGroup, const int fromLeft, const int fromTop, const int fromRow,
            const int fromOffset, const string fromWave, const bool fromParent) {
        string tooltip = this.rowValues[fromOffset];
        if (!fromColumns.isColumnVisible(1)) {
            tooltip = "件数 " + this.rowValues[fromOffset + 1] + " / 平均 " + this.rowValues[fromOffset + 3]
                + " pips\n" + tooltip;
        }

        for (int j = 0; j < 6; j++) {
            if (!fromColumns.isColumnVisible(j)) {
                continue;
            }

            string value = fromWave;
            if (j == 0 && fromParent) {
                value = "第" + value + "波";
            } else if (j > 0) {
                value = this.rowValues[fromOffset + j];
            }

            int left = fromLeft + fromColumns.left(j);
            int width = fromColumns.width(j);
            string key = fromGroup + "Row" + IntegerToString(fromRow) + "Cell" + IntegerToString(j);
            int top = fromTop + 36 + fromRow * 20;
            color background = C'29,36,47';
            if (fromRow % 2 == 1) {
                background = C'35,43,55';
            }

            fromElements.drawBackground(key + "Background", left, top, width + 1, 21, background, 31, tooltip);
            int alignment = 2;
            if (j == 0) {
                alignment = 0;
            }

            fromElements.drawText(key, value, left + 4, top + 4, width - 8, 9, clrWhiteSmoke, tooltip, alignment);
        }
    }
};

#endif // MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH
