//+------------------------------------------------------------------+
//|                                        ElliotPanelStatistics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_STATISTICS_MQH
#define MSTNG_ELLIOT_PANEL_STATISTICS_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\ElliotPanelRangeReference.mqh>

/**
 * 波動パネルのH1・H4参考統計と閾値までの値幅を描画する。
 * 銘柄ごとの統計を保持し、操作状態と描画先はパネルから受け取る。
 */
class ElliotPanelStatistics {
public:
    /**
     * 最初の列から背景の巡回を開始する。
     */
    ElliotPanelStatistics() {
        this.auditColumn = 0;
        this.compactColumns = false;
    }

    /**
     * 表示中の銘柄のH1・H4統計を同じ表で切り替え、パネルの高さを維持する。
     */
    void draw(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, ElliotPanelElements &fromElements) {
        DrawSyncScope syncScope(syncStatistics);
        this.compactColumns = fromLayout.compact;
        this.statistics.selectSymbol(fromData.symbolName, fromControls.statisticsTimeFrame);
        string frame = "H1";
        string h1Label = "[H1]";
        string h4Label = "H4";
        if (fromControls.statisticsTimeFrame == PERIOD_H4) {
            frame = "H4";
            h1Label = "H1";
            h4Label = "[H4]";
        }

        string title = frame + "値幅統計 ▼";
        if (fromControls.statisticsExpanded) {
            title = frame + "値幅統計 ▲";
        }

        fromElements.drawButton("StatisticsToggle", title, "全期間参考統計の開閉。分析・売買判定には使用しません。",
            fromLayout.contentLeft, fromLayout.statisticsTop, 150, true);
        fromElements.drawButton("StatisticsFrameH1", h1Label, "H1の従来条件の統計を表示します。",
            fromLayout.contentLeft + 156, fromLayout.statisticsTop, 42, true);
        fromElements.drawButton("StatisticsFrameH4", h4Label, "H4・EXCLUDEの統計を表示します。",
            fromLayout.contentLeft + 202, fromLayout.statisticsTop, 42, true);
        if (this.compactColumns && !fromLayout.showStatistics) {
            this.drawRangeRemaining(fromData, fromLayout, fromControls, fromElements);

            return;
        }

        string period = this.statistics.getPeriodText() + " / pips / 全期間参考";
        if (fromControls.statisticsTimeFrame == PERIOD_H4) {
            period = this.statistics.getPeriodText() + " / pips / EXCLUDE参考";
        }

        fromElements.drawText("StatisticsPeriod", period,
            fromLayout.contentLeft + 252, fromLayout.statisticsTop + 3, fromLayout.contentWidth - 252, 9, clrSilver,
            "元通貨pips。保存当時までの統計ではありません。\n" + this.statistics.getQuality());
        if (!fromLayout.showStatistics) {
            return;
        }

        this.drawRangeRemaining(fromData, fromLayout, fromControls, fromElements);
        if (this.statistics.getStatus() != "") {
            fromElements.drawText("StatisticsStatus", fromData.symbolName + " / " + this.statistics.getStatus(),
                fromLayout.contentLeft, fromLayout.statisticsTop + 56, fromLayout.contentWidth, 10, clrSilver);

            return;
        }

        int halfWidth = (fromLayout.contentWidth - 12) / 2;
        int rightLeft = fromLayout.contentLeft + halfWidth + 12;
        fromElements.drawText("StatisticsParentTitle", "親波", fromLayout.contentLeft,
            fromLayout.statisticsTop + 55, halfWidth, 10, clrWhiteSmoke);
        string subTitle = "副次波";
        if (fromControls.statisticsTimeFrame == PERIOD_H4) {
            subTitle = "副次形状";
        }

        fromElements.drawText("StatisticsSubTitle", subTitle, rightLeft,
            fromLayout.statisticsTop + 55, 64, 10, clrWhiteSmoke);
        string choices[] = {"全体", "親1", "親3", "親5"};
        int numbers[] = {-1, 1, 3, 5};
        for (int i = 0; i < 4; i++) {
            string text = choices[i];
            if (fromControls.statisticsParent == numbers[i]) {
                text = "[" + text + "]";
            }

            fromElements.drawButton("StatisticsParent" + IntegerToString(i), text,
                "副次波の対象を切り替えます。全体には複数親番号にまたがる形状も含みます。",
                rightLeft + 66 + i * 52, fromLayout.statisticsTop + 51, 48, true);
        }

        bool changed = this.cachedSymbol != fromData.symbolName || this.cachedFrame != fromControls.statisticsTimeFrame;
        this.drawStatisticsTable(fromElements, true, -1, fromLayout.contentLeft,
            halfWidth, fromLayout.statisticsTop + 80, changed);
        this.drawStatisticsTable(fromElements, false, fromControls.statisticsParent, rightLeft,
            halfWidth, fromLayout.statisticsTop + 80, changed || this.cachedParent != fromControls.statisticsParent);
        this.cachedSymbol = fromData.symbolName;
        this.cachedFrame = fromControls.statisticsTimeFrame;
        this.cachedParent = fromControls.statisticsParent;
        fromElements.drawText("StatisticsNote", "全期間終了時点の参考統計 / 保存当時までの統計ではありません / 採用条件は各行の説明",
            fromLayout.contentLeft, fromLayout.statisticsTop + 204, fromLayout.contentWidth, 9, clrSilver);
    }

    /**
     * セル背景の再作成で既存文字を覆わないよう、破損した表は次世代へまとめて復旧する。
     */
    bool backgroundsMissing(const long fromChartId, const string fromPrefix, const bool fromDistributed = false) {
        DrawSyncScope syncScope(syncStatistics);
        int first = 0;
        int end = 6;
        if (fromDistributed) {
            first = this.auditColumn;
            end = first + 1;
            this.auditColumn = end % 6;
        }

        string groups[] = {"StatisticsMain", "StatisticsSub"};
        for (int i = 0; i < 2; i++) {
            string group = groups[i];
            if (DrawSyncTiming::findObject(fromChartId, fromPrefix + group + "Header0") < 0) {
                continue;
            }

            int rowCount = 3 + i;
            for (int j = first; j < end; j++) {
                if (!this.isColumnVisible(j)) {
                    continue;
                }

                string header = fromPrefix + group + "Header" + IntegerToString(j) + "Background";
                if (DrawSyncTiming::findObject(fromChartId, header) < 0) {
                    return true;
                }

                for (int k = 0; k < rowCount; k++) {
                    string cell = fromPrefix + group + "Row" + IntegerToString(k)
                        + "Cell" + IntegerToString(j) + "Background";
                    if (DrawSyncTiming::findObject(fromChartId, cell) < 0) {
                        return true;
                    }
                }
            }
        }

        return false;
    }

private:
    /** 親波・副次波の両方で次に照合する列。 */
    int auditColumn;

    /** 直近の描画と次回の背景確認で共通の表示列を使用する。 */
    bool compactColumns;

    /** 表示銘柄の組み込み参考統計。 */
    ElliotWaveStatistics statistics;

    /** 表示文字列を作成した銘柄。 */
    string cachedSymbol;

    /** 統計の集計時間足。 */
    ENUM_TIMEFRAMES cachedFrame;

    /** 副次波の親番号。 */
    int cachedParent;

    /** 親3行と副次4行の各行に説明と5つの集計値を保持する。 */
    string rowValues[42];

    /**
     * コンパクト幅では件数と平均をツールチップに移す。
     */
    bool isColumnVisible(const int fromColumn) {
        return !this.compactColumns || (fromColumn != 1 && fromColumn != 3);
    }

    /**
     * M5保存観測のH1とすべてのH4は、画面で選択した親区間を参考P50と比較する。
     * 現在・保存アラート・補正履歴のH1は、各分析で取得した閾値と残りを維持する。
     */
    void drawRangeRemaining(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, ElliotPanelElements &fromElements) {
        string labels[];
        string tooltip = fromData.h1RangeRemainingTooltip;
        color remainingColor = fromData.h1RangeRemainingColor;
        bool savedObservation = fromControls.savedMode && fromData.allowLive && fromData.savedAlertId == 0;
        if (fromControls.statisticsTimeFrame == PERIOD_H4 || savedObservation) {
            ElliotTableRowData row;
            row.clear();
            for (int i = 0; i < fromData.rowCount && i < 8; i++) {
                if (fromData.frames[i].timeFrame == fromControls.statisticsTimeFrame) {
                    row = fromData.frames[i].row;
                    break;
                }
            }

            string source = "現在";
            if (fromControls.savedMode) {
                source = "保存";
            }

            remainingColor = ElliotPanelRangeReference::fill(row, this.statistics, fromControls.statisticsTimeFrame,
                source, labels, tooltip);
        } else {
            ArrayResize(labels, 4);
            labels[0] = fromData.h1RangeTargetText;
            labels[1] = "値幅 " + fromData.h1RangeValueText;
            labels[2] = "閾値 " + fromData.h1RangeThresholdText;
            labels[3] = fromData.h1RangeRemainingText;
        }

        if (!fromLayout.showStatistics) {
            fromElements.drawText("StatisticsRemaining3", labels[3] + "  " + labels[0] + "  " + labels[1]
                + "  " + labels[2], fromLayout.contentLeft + 252, fromLayout.statisticsTop + 3,
                fromLayout.contentWidth - 252, 10, remainingColor, tooltip);

            return;
        }

        int positions[] = {0, 20, 45, 75, 100};
        for (int i = 0; i < 4; i++) {
            int left = fromLayout.contentLeft + fromLayout.contentWidth * positions[i] / 100;
            int width = fromLayout.contentWidth * (positions[i + 1] - positions[i]) / 100;
            color textColor = clrSilver;
            if (i == 3) {
                textColor = remainingColor;
            }

            fromElements.drawText("StatisticsRemaining" + IntegerToString(i), labels[i], left,
                fromLayout.statisticsTop + 29, width - 4, 10, textColor, tooltip);
        }
    }

    /**
     * 親波3行または副次波4行を罫線付きの表で描画する。
     * 背景を文字より先に作成し、数値は右揃え、波動名は左揃えにする。
     */
    void drawStatisticsTable(ElliotPanelElements &fromElements, const bool fromParent,
            const int fromParentNumber, const int fromLeft, const int fromWidth, const int fromTop,
            const bool fromChanged) {
        string group = "StatisticsSub";
        if (fromParent) {
            group = "StatisticsMain";
        }

        string labels[] = {"波動", "件数", "中央値", "平均", "P75", "P90"};
        int positions[] = {0, 20, 32, 49, 66, 83, 100};
        if (this.compactColumns) {
            positions[1] = 28;
            positions[2] = 28;
            positions[3] = 52;
            positions[4] = 52;
            positions[5] = 76;
        }

        string waves[] = {"i", "iii", "v", "CHANGED"};
        int count = 4;
        if (fromParent) {
            waves[0] = "1";
            waves[1] = "3";
            waves[2] = "5";
            count = 3;
        }

        // 隣接セルの境界を1px重ね、外枠・縦罫線・横罫線の太さを揃える。
        for (int i = 0; i < 6; i++) {
            if (!this.isColumnVisible(i)) {
                continue;
            }

            int left = fromLeft + fromWidth * positions[i] / 100;
            int width = fromLeft + fromWidth * positions[i + 1] / 100 - left;
            string tooltip = labels[i];
            if (i == 2) {
                tooltip = "中央値（P50）：集計した値幅の50％がこの値以下になる境目。";
            } else if (i == 4) {
                tooltip = "P75：集計した値幅の75％がこの値以下になる境目。波動が終了する確率ではありません。";
            } else if (i == 5) {
                tooltip = "P90：集計した値幅の90％がこの値以下になる境目。波動が終了する確率ではありません。";
            }

            fromElements.drawBackground(group + "Header" + IntegerToString(i) + "Background",
                left, fromTop, width + 1, 37, C'45,53,66', 31, tooltip);
            int textTop = fromTop + 11;
            if (i == 2) {
                textTop = fromTop + 3;
                fromElements.drawText(group + "MedianPercentile", "（P50）", left + 4, fromTop + 19,
                    width - 8, 9, clrWhiteSmoke, tooltip, 1);
            }

            fromElements.drawText(group + "Header" + IntegerToString(i), labels[i], left + 4, textTop,
                width - 8, 9, clrWhiteSmoke, tooltip, 1);
        }

        for (int i = 0; i < count; i++) {
            int offset = i * 6;
            if (!fromParent) {
                offset += 18;
            }

            if (fromChanged) {
                this.rowValues[offset] = this.statistics.getTooltip(fromParent, fromParentNumber, waves[i]);
                for (int k = 1; k < 6; k++) {
                    this.rowValues[offset + k] = this.statistics.getCell(fromParent, fromParentNumber, waves[i], k - 1);
                }
            }

            string tooltip = this.rowValues[offset];
            if (this.compactColumns) {
                tooltip = "件数 " + this.rowValues[offset + 1] + " / 平均 " + this.rowValues[offset + 3]
                    + " pips\n" + tooltip;
            }

            for (int j = 0; j < 6; j++) {
                if (!this.isColumnVisible(j)) {
                    continue;
                }

                string value = waves[i];
                if (j == 0 && fromParent) {
                    value = "第" + value + "波";
                } else if (j > 0) {
                    value = this.rowValues[offset + j];
                }

                int left = fromLeft + fromWidth * positions[j] / 100;
                int width = fromLeft + fromWidth * positions[j + 1] / 100 - left;
                string key = group + "Row" + IntegerToString(i) + "Cell" + IntegerToString(j);
                int top = fromTop + 36 + i * 20;
                color background = C'29,36,47';
                if (i % 2 == 1) {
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
    }
};

#endif // MSTNG_ELLIOT_PANEL_STATISTICS_MQH
