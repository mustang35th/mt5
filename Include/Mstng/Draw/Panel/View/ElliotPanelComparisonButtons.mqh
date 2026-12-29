//+------------------------------------------------------------------+
//|                                 ElliotPanelComparisonButtons.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH
#define MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDisplayDataResolver.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\ElliotPanelMessage.mqh>
#include <Mstng\Draw\Panel\View\ElliotPanelHeaderLayout.mqh>

/**
 * 現在・保存波動の補正比較ボタンの文言と有効状態を描画する。
 */
class ElliotPanelComparisonButtons {
public:
    /**
     * 現在表示の元・補正後・最新への切替ボタンを描画する。
     */
    static void drawLiveButtons(const ElliotPanelLayout &fromLayout, ElliotPanelElements &fromElements,
            const ElliotPanelControls &fromControls, const ElliotPanelComparisonData &fromLive) {
        string originalLabel = "元";
        string correctedLabel = "補正後";
        if (ElliotPanelDisplayDataResolver::showsOriginal(fromControls.liveAnalysisMode)) {
            originalLabel = "[元]";
        } else if (ElliotPanelDisplayDataResolver::showsCorrected(fromLive.available, fromControls.liveAnalysisMode)) {
            correctedLabel = "[補正後]";
        }

        string originalTooltip = ElliotPanelMessage::getComparisonTooltip(true, fromLive);
        string correctedTooltip = ElliotPanelMessage::getComparisonTooltip(false, fromLive);
        bool canReturn = fromControls.canSelectLiveMode(ELLIOT_PANEL_ANALYSIS_CURRENT, fromLive.available);
        string latestTooltip = ElliotPanelMessage::getLatestTooltip(!canReturn);

        fromElements.drawButton("ComparisonOriginal", originalLabel, originalTooltip,
            fromLayout.getNavigationLeft(0), fromLayout.navigationTop,
            fromLayout.navigationWidth, fromControls.canSelectLiveMode(ELLIOT_PANEL_ANALYSIS_ORIGINAL, fromLive.available));
        fromElements.drawButton("ComparisonCorrected", correctedLabel, correctedTooltip,
            fromLayout.getNavigationLeft(1), fromLayout.navigationTop,
            fromLayout.navigationWidth, fromControls.canSelectLiveMode(ELLIOT_PANEL_ANALYSIS_CORRECTED, fromLive.available));
        fromElements.drawButton("ComparisonLatest", "最新へ", latestTooltip,
            fromLayout.getNavigationLeft(2), fromLayout.navigationTop, 78, canReturn);
    }

    /**
     * 保存波動の元波動・補正後または2足補正ボタンを描画する。
     */
    static void drawSavedButtons(const ElliotPanelHeaderLayout &fromHeader, ElliotPanelElements &fromElements,
            const ElliotPanelControls &fromControls, const ElliotPanelComparisonData &fromSaved) {
        string comparisonLabel = "補正後";
        if (fromSaved.isDoubleCorrection()) {
            comparisonLabel = "2足補正";
        }

        string tooltip = ElliotPanelMessage::getSavedComparisonTooltip(fromSaved);

        fromElements.drawButton("SavedOriginal", "元波動", "保存時の元の波動を表示します。\n" + fromSaved.reason,
            fromHeader.buttonLeft, fromHeader.buttonTop, 52, fromControls.canSelectSavedCorrection(false, fromSaved.available));
        fromElements.drawButton("SavedComparison", comparisonLabel, tooltip, fromHeader.buttonLeft + 56, fromHeader.buttonTop, 52,
            fromControls.canSelectSavedCorrection(true, fromSaved.available));
    }
};

#endif // MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH
