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
#include <Mstng\Draw\Panel\ElliotStatisticsBackgroundCheck.mqh>
#include <Mstng\Draw\Panel\Table\ElliotStatisticsTableLayout.mqh>
#include <Mstng\Draw\Panel\View\ElliotStatisticsTableView.mqh>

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
        this.backgroundCheck.initialize();
        this.columns.prepare(false, 100);
        this.cachedDpi = 0;
    }

    /**
     * 表示中の銘柄のH1・H4統計を同じ表で切り替え、パネルの高さを維持する。
     */
    void draw(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, ElliotPanelElements &fromElements) {
        DrawSyncScope syncScope(syncStatistics);
        int halfWidth = (fromLayout.contentWidth - 12) / 2;
        this.columns.prepare(fromLayout.compact, halfWidth);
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
        if (fromLayout.compact && !fromLayout.showStatistics) {
            this.cachedDpi = 0;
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
            this.cachedDpi = 0;
            return;
        }

        this.drawRangeRemaining(fromData, fromLayout, fromControls, fromElements);
        if (this.statistics.getStatus() != "") {
            this.cachedDpi = 0;
            fromElements.drawText("StatisticsStatus", fromData.symbolName + " / " + this.statistics.getStatus(),
                fromLayout.contentLeft, fromLayout.statisticsTop + 56, fromLayout.contentWidth, 10, clrSilver);

            return;
        }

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

        this.drawFixedTables(fromData, fromLayout, fromControls, fromElements, rightLeft);
        fromElements.drawText("StatisticsNote", "全期間終了時点の参考統計 / 保存当時までの統計ではありません / 採用条件は各行の説明",
            fromLayout.contentLeft, fromLayout.statisticsTop + 204, fromLayout.contentWidth, 9, clrSilver);
    }

    /**
     * セル背景の再作成で既存文字を覆わないよう、破損した表は次世代へまとめて復旧する。
     */
    bool backgroundsMissing(const long fromChartId, const string fromPrefix, const bool fromDistributed = false) {
        return this.backgroundCheck.backgroundsMissing(fromChartId, fromPrefix, this.columns, fromDistributed);
    }

private:
    /** 統計背景の確認と中断位置。 */
    ElliotStatisticsBackgroundCheck backgroundCheck;

    /** 直近の描画と次回の背景確認で共通の表示列を使用する。 */
    ElliotStatisticsTableLayout columns;

    /** 親波・副次波の見出しとセル。 */
    ElliotStatisticsTableView tableView;

    /** 表示銘柄の組み込み参考統計。 */
    ElliotWaveStatistics statistics;

    /** 表示文字列を作成した銘柄。 */
    string cachedSymbol;

    /** 統計の集計時間足。 */
    ENUM_TIMEFRAMES cachedFrame;

    /** 副次波の親番号。 */
    int cachedParent;

    /** 直近の固定表の左端。 */
    int cachedLeft;

    /** 直近の統計領域の上端。 */
    int cachedTop;

    /** 直近の統計領域の幅。 */
    int cachedWidth;

    /** 直近の固定表がコンパクト表示の場合true。 */
    bool cachedCompact;

    /** 直近の固定表を描画したDPI。再利用できない場合は0。 */
    int cachedDpi;

    /**
     * 同じ統計と配置なら固定セルを再利用する。残り値幅・操作ボタン・背景監査は別途更新する。
     */
    void drawFixedTables(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, ElliotPanelElements &fromElements, const int fromRightLeft) {
        bool changed = this.cachedSymbol != fromData.symbolName || this.cachedFrame != fromControls.statisticsTimeFrame;
        bool subChanged = changed || this.cachedParent != fromControls.statisticsParent;
        int dpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        if (!subChanged && dpi > 0 && this.cachedDpi == dpi && this.cachedCompact == fromLayout.compact
                && this.cachedLeft == fromLayout.contentLeft && this.cachedTop == fromLayout.statisticsTop
                && this.cachedWidth == fromLayout.contentWidth && this.tableView.retain(fromElements)) {
            return;
        }

        this.tableView.draw(fromElements, this.columns, this.statistics, true, -1, fromLayout.contentLeft,
            fromLayout.statisticsTop + 80, changed);
        this.tableView.draw(fromElements, this.columns, this.statistics, false, fromControls.statisticsParent, fromRightLeft,
            fromLayout.statisticsTop + 80, subChanged);

        this.cachedSymbol = fromData.symbolName;
        this.cachedFrame = fromControls.statisticsTimeFrame;
        this.cachedParent = fromControls.statisticsParent;
        this.cachedLeft = fromLayout.contentLeft;
        this.cachedTop = fromLayout.statisticsTop;
        this.cachedWidth = fromLayout.contentWidth;
        this.cachedCompact = fromLayout.compact;
        this.cachedDpi = 0;
        if (fromElements.drawingSucceeded) {
            this.cachedDpi = dpi;
        }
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
};

#endif // MSTNG_ELLIOT_PANEL_STATISTICS_MQH
