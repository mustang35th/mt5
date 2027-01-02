//+------------------------------------------------------------------+
//|                                        ElliotPanelHeaderView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_HEADER_VIEW_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_HEADER_VIEW_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelCorrectionFilter.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelComparisonButtons.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelHeaderLayout.mqh>

/**
 * 波動パネルの見出し、補正比較、履歴移動と絞り込みの描画を担当する。
 */
class ElliotPanelHeaderView {
public:
    /**
     * 波動パネルの現在・保存見出しと、履歴操作パネルを描画する。
     */
    void drawHeader(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements, ElliotPanelControls &fromControls,
            const bool fromLiveEnabled, const ElliotPanelComparisonData &fromLive,
            const bool fromHasSavedComparison, const ElliotPanelComparisonData &fromSaved) {
        string mode = "現在";
        color modeColor = clrAqua;
        if (fromControls.savedMode) {
            mode = "保存";
            modeColor = clrGold;
        }

        string title = "波動パネル｜" + mode + "｜" + fromData.symbolName;
        if (fromControls.savedMode && fromData.savedAlertId > 0 && fromData.allowLive) {
            title = "保存アラート｜" + fromData.symbolName;
        }

        if (fromData.title != "") {
            title += " / " + fromData.title;
        }

        ElliotPanelHeaderLayout header;
        header.prepare(fromLayout, fromControls.savedMode, fromHasSavedComparison);
        if (!fromControls.savedMode && fromLiveEnabled) {
            ElliotPanelComparisonButtons::drawLiveButtons(fromLayout, fromElements, fromControls, fromLive);
        }

        fromElements.drawText("Title", title,
            fromLayout.contentLeft, fromLayout.getTitleTop(), header.titleWidth, 12, modeColor);
        fromElements.drawButton("Close", "×", "波動パネルを閉じる",
            fromLayout.closeLeft, fromLayout.getButtonTop(), 24, true);
        if (fromLayout.savedRowsButtonLeft > 0) {
            string rowsText = "M5まで";
            string rowsHint = "保存した下位足をM5まで表示します。";
            if (fromControls.savedToM5) {
                int index = fromControls.savedChartRows(fromData) - 1;
                rowsText = fromData.frames[index].row.timeFrameLabel + "まで";
                rowsHint = "チャートと同じ時間足と上位足だけを表示します。";
            }

            fromElements.drawButton("SavedRows", rowsText, rowsHint,
                fromLayout.savedRowsButtonLeft, fromLayout.getButtonTop(), 80, true);
        }

        if (fromLayout.widthButtonLeft > 0) {
            string widthText = "コンパクト";
            if (fromControls.compact) {
                widthText = "通常幅";
            }

            fromElements.drawButton("Width", widthText, "波動パネルの幅を切り替えます。選択中の波動・詳細・統計は維持します。",
                fromLayout.widthButtonLeft, fromLayout.getButtonTop(), 94, true);
        }

        string expandText = "詳細 ▼";
        if (fromControls.expanded) {
            expandText = "一覧 ▲";
        }

        fromElements.drawButton("Expand", expandText, "波動詳細パネル・通貨強弱パネル・追加指標の表示を切り替えます。",
            fromLayout.getExpandLeft(), fromLayout.getButtonTop(), 80, true);

        if (fromControls.savedMode) {
            this.drawNavigation(fromData, fromLayout, fromElements, header.navigationLabelWidth,
                header.navigationOffset, fromHasSavedComparison);
        }

        if (fromHasSavedComparison) {
            ElliotPanelComparisonButtons::drawSavedButtons(header, fromElements, fromControls, fromSaved);
            if (header.closeFilter) {
                fromControls.savedFilterOpen = false;
            }

            this.drawSavedFilter(fromLayout, fromElements, fromControls, header.filterTop, header.filterWidth);
        }

        bool hideMetadata = fromHasSavedComparison && fromControls.savedFilterOpen;
        header.reserveOptions(fromLayout.contentLeft, fromControls);
        if (!hideMetadata && header.alertFilterLeft > 0) {
            string filter = "アラート:全件";
            if (fromControls.alertHidden) {
                filter = "アラート:OFF";
            } else if (fromControls.alertEntryOnly) {
                filter = "アラート:ENTRY";
            }

            fromElements.drawButton("AlertFilter", filter, "保存アラートの表示をOFF・ENTRY・全件の順に切り替えます。M1はOFF・ENTRYのみ。保存条件は変わりません。",
                header.alertFilterLeft, fromLayout.metadataTop - 2, 124, true);
        }

        if (!hideMetadata && header.savedSourceLeft > 0) {
            string source = "保存波動";
            if (fromControls.alertSourceCount > 0) {
                source = "アラート " + IntegerToString(fromControls.alertSourceCount) + "件";
            }

            fromElements.drawButton("SavedSource", source, "同じ足の保存波動と保存アラートを切り替えます。複数の場合は最後の記録から表示します。",
                header.savedSourceLeft, fromLayout.metadataTop - 2, 132, true);
        }

        if (!hideMetadata && header.autoReturnLeft > 0) {
            string label = "自動:OFF";
            if (fromControls.autoReturnSeconds > 0) {
                label = "自動:" + IntegerToString(fromControls.autoReturnSeconds) + "秒";
            }

            fromElements.drawButton("AutoReturn", label, "無操作で最新へ戻るまでの時間を60秒、120秒、300秒、OFFの順に切り替えます。",
                header.autoReturnLeft, fromLayout.metadataTop - 2, 100, true);
        }

        this.drawClock(fromData, fromLayout, fromElements, header, hideMetadata);
    }

    /**
     * 時刻と補足欄だけを更新する。保存フィルターを開いた場合は補足欄を隠す。
     */
    void drawClock(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements, const ElliotPanelHeaderLayout &header, const bool fromHideMetadata) {
        fromElements.drawText("Time", fromData.headerTime, header.timeLeft, fromLayout.timeTop,
            header.timeWidth, 12, clrWhite);
        if (fromHideMetadata) {
            return;
        }

        string metadata = fromData.metadata;
        if (StringLen(fromData.status) > 0 && fromData.rowCount > 0) {
            metadata = fromData.status + " / " + metadata;
        }

        fromElements.drawText("Metadata", metadata, fromLayout.contentLeft, fromLayout.metadataTop,
            header.metadataWidth, 9, clrSilver);
    }

private:
    /**
     * 保存表示の前後移動と、現在への復帰または代替操作を描画する。
     */
    void drawNavigation(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements, const int fromLabelWidth,
            const int fromOffset, const bool fromHasSavedComparison) {
        if (fromLabelWidth > 0 && !fromHasSavedComparison) {
            fromElements.drawText("NavigationTitle", "履歴操作パネル",
                fromLayout.navigationLeft + fromOffset - fromLabelWidth,
                fromLayout.navigationTop + 3, fromLabelWidth - 6, 9, clrSilver,
                "履歴操作パネル：前・次で保存記録を選択し、現在表示や補正前後の表示を切り替えます。");
        }

        fromElements.drawButton("Previous", "◀ 前", "履歴操作パネル：表示範囲内の古い保存データへ移動します。",
            fromLayout.getNavigationLeft(0) + fromOffset, fromLayout.navigationTop,
            fromLayout.navigationWidth, fromData.canPrevious);
        fromElements.drawButton("Next", "次 ▶", "履歴操作パネル：表示範囲内の新しい保存データへ移動します。",
            fromLayout.getNavigationLeft(1) + fromOffset, fromLayout.navigationTop,
            fromLayout.navigationWidth, fromData.canNext);
        if (fromData.allowLive) {
            fromElements.drawButton("Live", "現在へ", "履歴操作パネル：最新の分析結果へ戻ります。",
                fromLayout.getNavigationLeft(2) + fromOffset, fromLayout.navigationTop, 78, true);
        } else if (fromData.alternateLabel != "") {
            fromElements.drawButton("Live", fromData.alternateLabel, "保存時の補正前・補正後を切り替えます。判定結果は変わりません。",
                fromLayout.getNavigationLeft(2) + fromOffset, fromLayout.navigationTop, 78, true);
        }
    }

    /**
     * 前・次の絞り込みを表示し、展開中だけメタデータの行を選択肢に使う。
     */
    void drawSavedFilter(const ElliotPanelLayout &fromLayout, ElliotPanelElements &fromElements,
            const ElliotPanelControls &fromControls, const int fromTop, const int fromWidth) {
        string label = ElliotPanelCorrectionFilter::label(fromControls.savedFilterIndex, false);
        string tooltip = "前・次の移動条件を選択します。H1チャートでは各時間の代表記録が対象です。";
        if (ElliotPanelCorrectionFilter::isCompact(fromLayout.panelWidth)) {
            tooltip = "クリックで前・次の条件を順に切り替えます。" + ElliotPanelCorrectionFilter::orderText() + "の順です。";
        } else if (fromControls.savedFilterOpen) {
            label += " ▲";
        } else {
            label += " ▼";
        }
        if (fromWidth >= 118) {
            label = "移動 " + label;
        }

        fromElements.drawButton("SavedFilter", label, tooltip, fromLayout.contentLeft + fromLayout.contentWidth - fromWidth,
            fromTop, fromWidth, true);
        if (!fromControls.savedFilterOpen) {
            return;
        }

        int count = ElliotPanelCorrectionFilter::count();
        int step = fromLayout.contentWidth / count;
        for (int i = 0; i < count; i++) {
            string description = ElliotPanelCorrectionFilter::label(i, false);
            string choice = description;
            if (step < 70) {
                choice = ElliotPanelCorrectionFilter::label(i, true);
            }

            fromElements.drawButton("SavedFilterOption" + IntegerToString(i), choice, "前・次の移動対象：" + description,
                fromLayout.contentLeft + i * step, fromLayout.metadataTop, step - 3, i != fromControls.savedFilterIndex);
        }
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_HEADER_VIEW_MQH
