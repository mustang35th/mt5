//+------------------------------------------------------------------+
//|                                    ElliotStatisticsTableView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH
#define MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Draw\Panel\ElliotPanelAuditPolicy.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\Table\ElliotStatisticsTableLayout.mqh>

/**
 * 親波と副次波の見出し・セルを描画し、前回と同じ集計対象の説明と値を再利用する。
 */
class ElliotStatisticsTableView {
public:
    /**
     * 前回と同じ固定表の背景と文字を使用中にする。途中で照合できなければ同じ表を通常描画する。
     */
    bool retain(ElliotPanelElements &fromElements) {
        if (this.objectCount <= 0 || !fromElements.drawingSucceeded) {
            return false;
        }

        int delay = ElliotPanelAuditPolicy::labelDelayMs("Statistics");
        for (int i = 0; i < this.objectCount; i++) {
            if (!fromElements.objects.retainPanelObject(this.objectNames[i], this.backgrounds[i], delay)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 親波3行または副次波4行を描画する。集計対象が変わったときだけ値を読み直す。
     */
    void draw(ElliotPanelElements &fromElements, const ElliotStatisticsTableLayout &fromColumns,
            ElliotWaveStatistics &fromStatistics, const bool fromParent, const int fromParentNumber,
            const int fromLeft, const int fromTop, const bool fromChanged) {
        string group = fromColumns.groupName(fromParent);
        if (fromParent) {
            this.objectCount = 0;
        }

        string waves[] = {"i", "iii", "v", "CHANGED"};
        if (fromParent) {
            waves[0] = "1";
            waves[1] = "3";
            waves[2] = "5";
        }

        this.drawHeader(fromElements, fromColumns, group, fromLeft, fromTop);
        int count = fromColumns.rowCount(fromParent);
        for (int i = 0; i < count; i++) {
            int offset = fromColumns.rowOffset(fromParent, i);
            if (fromChanged) {
                this.rowValues[offset] = fromStatistics.getTooltip(fromParent, fromParentNumber, waves[i]);
                for (int k = 1; k < statisticsColumns; k++) {
                    this.rowValues[offset + k] = fromStatistics.getCell(fromParent, fromParentNumber, waves[i], k - 1);
                }
            }

            this.drawRow(fromElements, fromColumns, group, fromLeft, fromTop, i, offset, waves[i], fromParent);
        }
    }

private:
    /** 親3行と副次4行の各行に説明と5つの集計値を保持する。 */
    string rowValues[statisticsValues];

    /** 見出し2行とデータ7行の各6列に背景・文字、中央値の追加文字2件。 */
    string objectNames[statisticsObjects];

    /** 背景は統計表の専用巡回で確認する。 */
    bool backgrounds[statisticsObjects];

    /** 親・副次両表の要素数。容量を超えた描画は再利用しない。 */
    int objectCount;

    /**
     * 描画した世代の名前を記録する。表示列・位置を変更した場合は親表から記録し直す。
     */
    void remember(const string fromName, const bool fromBackground) {
        if (this.objectCount < 0 || this.objectCount >= ArraySize(this.objectNames)) {
            this.objectCount = -1;
            return;
        }

        this.objectNames[this.objectCount] = fromName;
        this.backgrounds[this.objectCount] = fromBackground;
        this.objectCount++;
    }

    /**
     * 統計項目とパーセンタイルの説明を配置する。
     */
    void drawHeader(ElliotPanelElements &fromElements, const ElliotStatisticsTableLayout &fromColumns,
            const string fromGroup, const int fromLeft, const int fromTop) {
        string labels[] = {"波動", "件数", "中央値", "平均", "P75", "P90"};

        // 隣接セルの境界を1px重ね、外枠・縦罫線・横罫線の太さを揃える。
        for (int i = 0; i < statisticsColumns; i++) {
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

            string key = fromColumns.headerName(fromGroup, i);
            string name = fromElements.objectPrefix + key;
            string backgroundKey = fromColumns.backgroundName(key);
            this.remember(fromElements.objectPrefix + backgroundKey, true);
            fromElements.drawBackground(backgroundKey,
                left, fromTop, width + 1, 37, C'45,53,66', 31, tooltip);
            int textTop = fromTop + 11;
            if (i == 2) {
                textTop = fromTop + 3;
                this.remember(fromElements.objectPrefix + fromGroup + "MedianPercentile", false);
                fromElements.drawText(fromGroup + "MedianPercentile", "（P50）", left + 4, fromTop + 19,
                    width - 8, 9, clrWhiteSmoke, tooltip, 1);
            }

            this.remember(name, false);
            fromElements.drawText(key, labels[i], left + 4, textTop,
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

        for (int j = 0; j < statisticsColumns; j++) {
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
            string key = fromColumns.cellName(fromGroup, fromRow, j);
            int top = fromTop + 36 + fromRow * 20;
            color background = C'29,36,47';
            if (fromRow % 2 == 1) {
                background = C'35,43,55';
            }

            string name = fromElements.objectPrefix + key;
            string backgroundKey = fromColumns.backgroundName(key);
            this.remember(fromElements.objectPrefix + backgroundKey, true);
            this.remember(name, false);
            fromElements.drawBackground(backgroundKey, left, top, width + 1, 21, background, 31, tooltip);
            int alignment = 2;
            if (j == 0) {
                alignment = 0;
            }

            fromElements.drawText(key, value, left + 4, top + 4, width - 8, 9, clrWhiteSmoke, tooltip, alignment);
        }
    }
};

#endif // MSTNG_ELLIOT_STATISTICS_TABLE_VIEW_MQH
