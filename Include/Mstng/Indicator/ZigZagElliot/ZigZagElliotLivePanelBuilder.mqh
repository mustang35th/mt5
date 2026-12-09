//+------------------------------------------------------------------+
//|                                 ZigZagElliotLivePanelBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIVE_PANEL_BUILDER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_LIVE_PANEL_BUILDER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Draw\ElliotPanelData.mqh>
#include <Mstng\Draw\ElliotPanelH1RangeWarningAdapter.mqh>
#include <Mstng\Draw\ElliotPanelJpyAdapter.mqh>
#include <Mstng\Draw\ElliotPanelLiveAdapter.mqh>
#include <Mstng\Elliot\H1RangeWarningAnalyzer.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 通常版の現在パネルへ、波動・通貨強弱・JPY換算・H1値幅注意を組み立てる。
 * 取得済みの分析とレートを使用し、再取得・描画・保存は行わない。
 */
class ZigZagElliotLivePanelBuilder {
public:
    /**
     * 現在表示用の各Adapterを順番に適用する。
     *
     * @param fromAnalysis 計算済みの現在分析。所有権は取得しない。
     * @param fromStrength 取得済みの通貨強弱。
     * @param fromConfig 通常版の表示・注意設定。
     * @param fromTimeFrame チャート時間足。H1以下で値幅注意を追加する。
     * @param fromConversion 分析更新時に取得したJPY換算レート。
     * @param fromData 出力先の表示用データ。
     * @return パネルの表示データを構築できた場合true。
     */
    static bool build(ElliotAll *fromAnalysis, const CurrencyStrengthExecutionInfo &fromStrength,
            const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const JpyPipConversion &fromConversion, ElliotPanelData &fromData) {
        string weightLabel = "均等";
        if (fromConfig.currencyStrengthVoteWeightMode == CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED) {
            weightLabel = "加重";
        }

        if (!ElliotPanelLiveAdapter::build(fromAnalysis, fromStrength,
                fromConfig.currencyStrengthEnabled, weightLabel, fromData)) {
            return false;
        }

        ElliotPanelJpyAdapter::apply(fromConversion, fromData, false);
        if (fromTimeFrame <= PERIOD_H1) {
            bool isBuy = false;
            if (fromAnalysis != NULL && fromAnalysis.elliotCurrent != NULL) {
                isBuy = fromAnalysis.elliotCurrent.isBuy;
            }

            H1RangeWarning warning;
            H1RangeWarningAnalyzer::build(fromAnalysis, fromConfig.h1RangeWarningEnabled,
                fromConfig.h1RangeWarningJpyPips, isBuy, fromConversion, warning, fromConfig.h1RangeWarningMode);
            ElliotPanelH1RangeWarningAdapter::apply(warning, false, false, fromData);
        }

        return true;
    }
};

#endif
