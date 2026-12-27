//+------------------------------------------------------------------+
//|                                 ElliotPanelComparisonButtons.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH
#define MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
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
        if (fromControls.liveAnalysisMode == ELLIOT_PANEL_ANALYSIS_ORIGINAL) {
            originalLabel = "[元]";
        } else if (fromLive.available) {
            correctedLabel = "[補正後]";
        }

        string originalTooltip = "補正前の波動をパネルとチャートに表示します。\n「補正後」と同じ判定時点の情報です。";
        string correctedTooltip = "売買方向を補正した波動をパネルとチャートに表示します。\n" + fromLive.reason
            + "\n補正されても、エントリー条件が成立したとは限りません。";
        if (!fromLive.available) {
            originalTooltip = "「元」は現在使えません。\n" + fromLive.reason
                + "\n補正前後の情報が揃った判定で使えます。";
            correctedTooltip = "「補正後」は現在使えません。\n" + fromLive.reason
                + "\n補正前後の情報が揃った判定で使えます。";
        }

        string latestTooltip = "比較表示を終了し、現在の足の表示に戻ります。補正が成立した足は補正後を優先します。";
        if (fromControls.liveAnalysisMode == ELLIOT_PANEL_ANALYSIS_CURRENT) {
            latestTooltip = "すでに最新の足を表示しています。補正が成立した足は補正後を優先します。\n「元」「補正後」の表示中に戻るためのボタンです。";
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
     * 保存波動の元波動・補正後または2足補正ボタンを描画する。
     */
    static void drawSavedButtons(const ElliotPanelHeaderLayout &fromHeader, ElliotPanelElements &fromElements,
            const ElliotPanelControls &fromControls, const ElliotPanelComparisonData &fromSaved) {
        string comparisonLabel = "補正後";
        if (fromSaved.secondCorrectionTimeFrame != PERIOD_CURRENT) {
            comparisonLabel = "2足補正";
        }

        string tooltip = "保存時の補正後の波動を表示します。現在の判定・チャート線は変更しません。\n"
            + fromSaved.reason;
        if (!fromSaved.available) {
            tooltip = "切り替えできません。\n" + fromSaved.reason;
        }

        fromElements.drawButton("SavedOriginal", "元波動", "保存時の元の波動を表示します。\n" + fromSaved.reason,
            fromHeader.buttonLeft, fromHeader.buttonTop, 52, fromControls.savedCorrected && fromSaved.available);
        fromElements.drawButton("SavedComparison", comparisonLabel, tooltip, fromHeader.buttonLeft + 56, fromHeader.buttonTop, 52,
            !fromControls.savedCorrected && fromSaved.available);
    }
};

#endif // MSTNG_ELLIOT_PANEL_COMPARISON_BUTTONS_MQH
