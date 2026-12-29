//+------------------------------------------------------------------+
//|                                         ElliotPanelDataState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_DATA_STATE_MQH
#define MSTNG_ELLIOT_PANEL_DATA_STATE_MQH

#include <Mstng\Draw\Panel\ElliotPanelContent.mqh>
#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelDisplayDataResolver.mqh>

/**
 * 現在と保存の表示データを別々に保持し、選択中の記録に対応する補正だけを参照する。
 */
class ElliotPanelDataState {
public:
    /** 最新の分析結果の表示用キャッシュ。 */
    ElliotPanelData liveData;

    /** 同じ判定時点の元・補正後。描画専用で分析参照を持たない。 */
    ElliotPanelComparisonData liveComparison;

    /** 選択した保存観測の補正前後。現在判定の比較とは混在させない。 */
    ElliotPanelComparisonData savedComparison;

    /** 保存観測の補正状態を取得済みの場合true。記録なしも含む。 */
    bool savedComparisonEnabled;

    /** 通常版の現在パネルで比較操作を表示する場合true。 */
    bool liveComparisonEnabled;

    /** 選択した保存時刻の表示用キャッシュ。 */
    ElliotPanelData savedData;

    /**
     * 初期状態では比較対象がない。
     */
    void initialize() {
        this.liveComparisonEnabled = false;
        this.savedComparisonEnabled = false;
    }

    /**
     * 新しく選択した記録には前の補正情報を適用しない。
     */
    void selectSaved(const ElliotPanelData &fromData) {
        this.savedComparisonEnabled = false;
        this.savedData = fromData;
    }

    /**
     * 表示内容が同じでも、補正を失って手動比較を解除する場合は更新を省略しない。
     */
    bool canReuseLiveComparison(const ElliotPanelComparisonData &fromData, const ElliotPanelControls &fromControls) {
        return this.liveComparisonEnabled && (fromData.available || !fromControls.isManualComparison())
            && ElliotPanelContent::sameComparison(this.liveComparison, fromData);
    }

    /**
     * 現在の比較対象が変わった時と補正がない時は自動表示への復帰を要求する。
     */
    bool updateLiveComparison(const ElliotPanelComparisonData &fromData) {
        bool changed = this.liveComparison.barTime != fromData.barTime
            || this.liveComparison.symbolName != fromData.symbolName || this.liveComparison.timeFrame != fromData.timeFrame;
        this.liveComparisonEnabled = true;
        this.liveComparison = fromData;

        return changed || !fromData.available;
    }

    /**
     * 保存観測と補正情報が同じ時刻・銘柄を示す場合のみ比較を許可する。
     */
    bool hasSavedComparison(const bool fromSavedMode) {
        return fromSavedMode && this.savedData.savedAlertId == 0 && this.savedComparisonEnabled
            && this.savedData.allowLive && this.savedData.savedTime == this.savedComparison.barTime
            && this.savedData.symbolName == this.savedComparison.symbolName;
    }

    /**
     * 比較対象または補正の取得可否が変わった場合だけ、表示の初期選択をやり直す。
     */
    bool updateSavedComparison(const ElliotPanelComparisonData &fromData, const bool fromSelectionChanged) {
        bool reset = fromSelectionChanged || !this.savedComparisonEnabled || this.savedComparison.barTime != fromData.barTime
            || this.savedComparison.symbolName != fromData.symbolName || this.savedComparison.available != fromData.available;
        this.savedComparison = fromData;
        this.savedComparisonEnabled = true;

        return reset;
    }

    /**
     * 保存・判定時比較・最新の一枚を選ぶ。異なる時点の行や値幅を組み合わせない。
     */
    ElliotPanelData getDisplayData(const ElliotPanelControls &fromControls) {
        if (fromControls.savedMode) {
            return ElliotPanelDisplayDataResolver::resolveSaved(this.savedData, this.savedComparison,
                this.hasSavedComparison(fromControls.savedMode), fromControls.savedCorrected);
        }

        return ElliotPanelDisplayDataResolver::resolveLive(this.liveData, this.liveComparison,
            fromControls.liveAnalysisMode);
    }
};

#endif // MSTNG_ELLIOT_PANEL_DATA_STATE_MQH
