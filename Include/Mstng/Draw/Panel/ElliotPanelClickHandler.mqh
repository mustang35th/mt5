//+------------------------------------------------------------------+
//|                                      ElliotPanelClickHandler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_CLICK_HANDLER_MQH
#define MSTNG_ELLIOT_PANEL_CLICK_HANDLER_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelRowSelection.mqh>
#include <Mstng\Draw\Panel\ElliotPanelWidthPreference.mqh>

/**
 * 波動パネルで受けたクリックをボタン操作または時間足行の選択に変換する。
 */
class ElliotPanelClickHandler {
public:
    /**
     * 対象パネルを照合し、操作キーを取得する。
     */
    bool prepare(const long fromChartId, const string fromPrefix, const string fromName) {
        if (fromPrefix == "" || StringFind(fromName, fromPrefix) != 0) {
            return false;
        }

        this.key = StringSubstr(fromName, StringLen(fromPrefix));

        return true;
    }

    /**
     * 操作状態を更新し、再描画を伴う幅変更だけを保存する。
     */
    ENUM_ELLIOT_PANEL_ACTION applyButton(ElliotPanelControls &fromControls, const int fromPanelWidth,
            const ElliotPanelData &fromSaved, const bool fromHasComparison, const bool fromSavedAvailable,
            const bool fromLiveEnabled, const bool fromLiveAvailable, ElliotPanelWidthPreference &fromPreference) {
        ENUM_ELLIOT_PANEL_ACTION action = fromControls.onButton(this.key, fromPanelWidth, fromSaved,
            fromHasComparison, fromSavedAvailable, fromLiveEnabled, fromLiveAvailable, this.redraw);
        if (this.key == "Width" && this.redraw && action != ELLIOT_PANEL_ACTION_NONE
                && action != ELLIOT_PANEL_ACTION_CLOSED) {
            fromPreference.save(fromControls.compact);
        }

        return action;
    }

    /**
     * 時間足行を選択できた場合に詳細を展開する。
     */
    void selectRow(ElliotPanelControls &fromControls, const ElliotPanelData &fromData,
            const string fromPrefix, const string fromName) {
        int frame = ElliotPanelRowSelection::clickedFrame(fromData, fromPrefix, fromName,
            fromControls.visibleRows(fromData));
        this.redraw = frame >= 0;
        if (this.redraw) {
            fromControls.selectedTimeFrame = frame;
            fromControls.expanded = true;
        }
    }

    /**
     * 操作後の再描画が必要かを返す。
     */
    bool needsDraw() { return this.redraw; }

    /**
     * 時間足構成や表の選択を変えない補正表示の切替か判定する。
     */
    bool switchesComparison() {
        return this.key == "SavedOriginal" || this.key == "SavedComparison"
            || this.key == "ComparisonOriginal" || this.key == "ComparisonCorrected" || this.key == "ComparisonLatest";
    }

private:
    /** 現在の描画世代の接頭辞を除いた名前。 */
    string key;

    /** 今回の操作で表示が変わった場合true。 */
    bool redraw;
};

#endif // MSTNG_ELLIOT_PANEL_CLICK_HANDLER_MQH
