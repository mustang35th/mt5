//+------------------------------------------------------------------+
//|                               ElliotPanelDisplayDataResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_DISPLAY_DATA_RESOLVER_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_DISPLAY_DATA_RESOLVER_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>

/**
 * 波動パネルへ渡す表示値を選択する。比較元の保存データや操作状態は変更しない。
 */
class ElliotPanelDisplayDataResolver {
public:
    /**
     * 現在の比較では「元」を明示した場合だけ補正前を使う。
     */
    static bool showsOriginal(const ENUM_ELLIOT_PANEL_ANALYSIS_MODE fromMode) {
        return fromMode == ELLIOT_PANEL_ANALYSIS_ORIGINAL;
    }

    /**
     * 現在・保存とも初期表示は補正後を優先し、元波動の指定と補正未取得時は除く。
     */
    static bool showsCorrected(const bool fromAvailable,
            const ENUM_ELLIOT_PANEL_ANALYSIS_MODE fromMode = ELLIOT_PANEL_ANALYSIS_CURRENT) {
        return fromAvailable && !showsOriginal(fromMode);
    }

    /**
     * 比較可能な足は補正後を優先し、「元」の選択中だけ判定時の元波動を返す。
     */
    static ElliotPanelData resolveLive(const ElliotPanelData &fromLive,
            const ElliotPanelComparisonData &fromComparison, const ENUM_ELLIOT_PANEL_ANALYSIS_MODE fromMode) {
        if (showsCorrected(fromComparison.available, fromMode)) {
            return fromComparison.corrected;
        }

        if (fromComparison.available) {
            return fromComparison.original;
        }

        return fromLive;
    }

    /**
     * 保存時刻・移動条件は選択した保存観測から引き継ぎ、対応する比較の波動だけを使う。
     */
    static ElliotPanelData resolveSaved(const ElliotPanelData &fromSaved,
            const ElliotPanelComparisonData &fromComparison, const bool fromHasComparison,
            const bool fromCorrected) {
        if (!fromHasComparison) {
            return fromSaved;
        }

        bool corrected = fromCorrected && fromComparison.available;
        ElliotPanelData data;
        if (fromComparison.available) {
            if (corrected) {
                data = fromComparison.corrected;
            } else {
                data = fromComparison.original;
            }

            if (fromSaved.rowCount == 5) {
                data.limitToH1();
            }
        } else {
            data = fromSaved;
        }

        data.title = "保存：元";
        if (fromComparison.isDoubleCorrection()) {
            data.title = "検証：元波動";
            if (corrected) {
                data.title = "検証：2足補正後";
            }
        } else if (corrected) {
            data.title = "保存：補正後";
        }

        data.observationPeriod = fromSaved.observationPeriod;
        data.savedTime = fromSaved.savedTime;
        data.savedAlertId = 0;
        data.allowLive = true;
        data.alternateLabel = "";
        data.canPrevious = fromSaved.canPrevious;
        data.canNext = fromSaved.canNext;
        data.headerTime = fromSaved.headerTime;
        data.metadata = fromSaved.metadata;
        data.status = fromComparison.reason;
        data.hint = fromSaved.hint + " / " + fromComparison.reason;

        return data;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_DISPLAY_DATA_RESOLVER_MQH
