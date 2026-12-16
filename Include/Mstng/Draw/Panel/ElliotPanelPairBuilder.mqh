//+------------------------------------------------------------------+
//|                                       ElliotPanelPairBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_PAIR_BUILDER_MQH
#define MSTNG_ELLIOT_PANEL_PAIR_BUILDER_MQH

#include <Mstng\Draw\Panel\Adapter\ElliotPanelJpyAdapter.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelLiveAdapter.mqh>

/**
 * 元分析と補正分析を同じ通貨強弱・JPY換算レートでパネルに固定する。
 * 分析やレートの再取得は行わず、片方だけの表示データを残さない。
 */
class ElliotPanelPairBuilder {
public:
    /**
     * 両方の波動情報を構築できた場合だけ、同じ換算レートを適用する。
     */
    static bool build(ElliotAll *fromOriginal, ElliotAll *fromCorrected,
            const CurrencyStrengthExecutionInfo &fromStrength, const bool fromStrengthEnabled,
            const string fromWeightLabel, const JpyPipConversion &fromConversion,
            ElliotPanelData &fromOriginalData, ElliotPanelData &fromCorrectedData) {
        if (!ElliotPanelLiveAdapter::build(fromOriginal, fromStrength, fromStrengthEnabled,
                fromWeightLabel, fromOriginalData)
                || !ElliotPanelLiveAdapter::build(fromCorrected, fromStrength, fromStrengthEnabled,
                    fromWeightLabel, fromCorrectedData)) {
            fromOriginalData.clear();
            fromCorrectedData.clear();

            return false;
        }

        ElliotPanelJpyAdapter::apply(fromConversion, fromOriginalData, false);
        ElliotPanelJpyAdapter::apply(fromConversion, fromCorrectedData, false);

        return true;
    }
};

#endif // MSTNG_ELLIOT_PANEL_PAIR_BUILDER_MQH
