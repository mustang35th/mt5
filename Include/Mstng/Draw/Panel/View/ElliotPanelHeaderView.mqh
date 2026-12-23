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
        if (fromData.title != "") {
            title += " / " + fromData.title;
        }

        // 履歴操作の名前はボタンと同じ段に置き、狭い幅ではツールチップに残す。
        int navigationLabelWidth = 0;
        int navigationOffset = 0;
        int titleWidth = fromLayout.titleWidth;
        if (fromControls.savedMode && fromLayout.panelWidth >= 480) {
            navigationLabelWidth = 112;
            if (fromLayout.headerHeight > 80) {
                navigationOffset = navigationLabelWidth;
            } else {
                titleWidth -= navigationLabelWidth;
            }
        } else if (!fromControls.savedMode && fromLiveEnabled) {
            this.drawLiveButtons(fromLayout, fromElements, fromControls, fromLive);
        }

        fromElements.drawText("Title", title,
            fromLayout.contentLeft, fromLayout.getTitleTop(), titleWidth, 12, modeColor);
        fromElements.drawButton("Close", "×", "波動パネルを閉じる",
            fromLayout.closeLeft, fromLayout.getButtonTop(), 24, true);
        if (fromControls.widthSwitch && fromLayout.panelWidth >= 260) {
            string widthText = "コンパクト";
            if (fromControls.compact) {
                widthText = "通常幅";
            }

            fromElements.drawButton("Width", widthText, "波動パネルの幅を切り替えます。選択中の波動・詳細・統計は維持します。",
                fromLayout.getExpandLeft() - 100, fromLayout.getButtonTop(), 94, true);
        }

        string expandText = "詳細 ▼";
        if (fromControls.expanded) {
            expandText = "一覧 ▲";
        }

        fromElements.drawButton("Expand", expandText, "波動詳細パネル・通貨強弱パネル・追加指標の表示を切り替えます。",
            fromLayout.getExpandLeft(), fromLayout.getButtonTop(), 80, true);

        if (fromControls.savedMode) {
            this.drawNavigation(fromData, fromLayout, fromElements, navigationLabelWidth,
                navigationOffset, fromHasSavedComparison);
        }

        int timeLeft = fromLayout.contentLeft;
        int timeWidth = fromLayout.contentWidth;
        int metadataWidth = fromLayout.contentWidth;
        if (fromHasSavedComparison) {
            string comparisonLabel = "補正後";
            if (fromSaved.secondCorrectionTimeFrame != PERIOD_CURRENT) {
                comparisonLabel = "2足補正";
            }

            string tooltip = "保存時の補正後の波動を表示します。現在の判定・チャート線は変更しません。\n"
                + fromSaved.reason;
            if (!fromSaved.available) {
                tooltip = "切り替えできません。\n" + fromSaved.reason;
            }

            int buttonLeft = fromLayout.navigationLeft + navigationOffset - navigationLabelWidth;
            int buttonTop = fromLayout.navigationTop;
            if (navigationLabelWidth == 0) {
                buttonLeft = timeLeft;
                buttonTop = fromLayout.timeTop;
                timeLeft += 112;
                timeWidth = MathMax(1, timeWidth - 112);
            }

            fromElements.drawButton("SavedOriginal", "元波動", "保存時の元の波動を表示します。\n" + fromSaved.reason,
                buttonLeft, buttonTop, 52, fromControls.savedCorrected && fromSaved.available);
            fromElements.drawButton("SavedComparison", comparisonLabel, tooltip, buttonLeft + 56, buttonTop, 52,
                !fromControls.savedCorrected && fromSaved.available);

            // 幅の狭いパネルでも前・次と比較ボタンの操作領域を維持する。
            int filterWidth = 118;
            int filterTop = fromLayout.timeTop;
            if (fromLayout.panelWidth >= 480) {
                timeWidth -= filterWidth + 4;
            } else if (!ElliotPanelCorrectionFilter::isCompact(fromLayout.panelWidth)) {
                filterTop = fromLayout.navigationTop;
                filterWidth = 82;
            } else {
                fromControls.savedFilterOpen = false;
                filterTop = fromLayout.metadataTop;
                filterWidth = 82;
                metadataWidth -= filterWidth + 4;
            }

            this.drawSavedFilter(fromLayout, fromElements, fromControls, filterTop, filterWidth);
        }

        fromElements.drawText("Time", fromData.headerTime, timeLeft, fromLayout.timeTop,
            timeWidth, 12, clrWhite);
        if (fromHasSavedComparison && fromControls.savedFilterOpen) {
            return;
        }

        string metadata = fromData.metadata;
        if (StringLen(fromData.status) > 0 && fromData.rowCount > 0) {
            metadata = fromData.status + " / " + metadata;
        }

        fromElements.drawText("Metadata", metadata, fromLayout.contentLeft, fromLayout.metadataTop,
            metadataWidth, 9, clrSilver);
    }

private:
    /**
     * 現在表示の元・補正後・最新への切替ボタンを描画する。
     */
    void drawLiveButtons(const ElliotPanelLayout &fromLayout, ElliotPanelElements &fromElements,
            const ElliotPanelControls &fromControls, const ElliotPanelComparisonData &fromLive) {
        string originalLabel = "元";
        string correctedLabel = "補正後";
        if (fromControls.liveAnalysisMode == ELLIOT_PANEL_ANALYSIS_ORIGINAL) {
            originalLabel = "[元]";
        } else if (fromControls.liveAnalysisMode == ELLIOT_PANEL_ANALYSIS_CORRECTED) {
            correctedLabel = "[補正後]";
        }

        string originalTooltip = "補正前の波動を表示します。\n「補正後」と同じ判定時点の情報です。";
        string correctedTooltip = "売買方向を補正した波動を表示します。\n" + fromLive.reason
            + "\n補正されても、エントリー条件が成立したとは限りません。";
        if (!fromLive.available) {
            originalTooltip = "「元」は現在使えません。\n" + fromLive.reason
                + "\n補正前後の情報が揃った判定で使えます。";
            correctedTooltip = "「補正後」は現在使えません。\n" + fromLive.reason
                + "\n補正前後の情報が揃った判定で使えます。";
        }

        string latestTooltip = "比較表示を終了し、最新の通常分析へ戻ります。";
        if (fromControls.liveAnalysisMode == ELLIOT_PANEL_ANALYSIS_CURRENT) {
            latestTooltip = "すでに最新の通常分析を表示しています。\n「元」「補正後」の表示中に戻るためのボタンです。";
        }

        fromElements.drawButton("ComparisonOriginal", originalLabel, originalTooltip,
            fromLayout.getNavigationLeft(0), fromLayout.navigationTop,
            fromLayout.navigationWidth, fromLive.available);
        fromElements.drawButton("ComparisonCorrected", correctedLabel, correctedTooltip,
            fromLayout.getNavigationLeft(1), fromLayout.navigationTop,
            fromLayout.navigationWidth, fromLive.available);
        fromElements.drawButton("ComparisonLatest", "最新へ", latestTooltip,
            fromLayout.getNavigationLeft(2), fromLayout.navigationTop, 78, fromControls.liveAnalysisMode != ELLIOT_PANEL_ANALYSIS_CURRENT);
    }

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
