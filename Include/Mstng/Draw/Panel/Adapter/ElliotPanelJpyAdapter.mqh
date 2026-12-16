//+------------------------------------------------------------------+
//|                                        ElliotPanelJpyAdapter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_JPY_ADAPTER_MQH
#define MSTNG_ELLIOT_PANEL_JPY_ADAPTER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 現在・保存の共通パネルへ、取得済みレートによるJPY換算pipsを設定する。
 */
class ElliotPanelJpyAdapter {
public:
    /**
     * 全時間足へ同じレートを適用し、現在換算・保存時換算の根拠をツールチップへ渡す。
     */
    static void apply(const JpyPipConversion &fromConversion, ElliotPanelData &fromData,
            const bool fromSaved = true) {
        string tooltip = "JPY換算：未記録";
        string mode = "保存時換算";
        string capturedLabel = "保存取得 SRV ";
        if (!fromSaved) {
            tooltip = "JPY換算：現在レート未取得";
            mode = "現在換算（分析更新時）";
            capturedLabel = "現在取得 SRV ";
        }

        if (fromConversion.status == "UNAVAILABLE") {
            tooltip = "JPY換算：保存時にレート取得不可";
            if (!fromSaved) {
                tooltip = "JPY換算：現在レート取得不可";
            }
        } else if (fromConversion.status != "UNRECORDED" && !fromConversion.isValid()) {
            tooltip = "JPY換算：保存値不正";
            if (!fromSaved) {
                tooltip = "JPY換算：現在レート不正";
            }
        } else if (fromConversion.isValid()) {
            tooltip = mode + "\nJPY換算pips（1 JPY pip = 0.01円）\n決済通貨→JPY："
                + DoubleToString(fromConversion.rate, 8) + "\n取得元：" + fromConversion.symbolName;
            if (fromConversion.status == "DIRECT_BID") {
                tooltip += " Bid";
            } else if (fromConversion.status == "INVERSE_ASK") {
                tooltip += " Askの逆数";
            } else {
                tooltip += " 固定換算";
            }

            tooltip += "\n" + capturedLabel + TimeUtil::formatYyyymmddhhmiss(fromConversion.capturedTime);
            if (fromConversion.rateTime > 0) {
                tooltip += "\n気配 SRV " + TimeUtil::formatYyyymmddhhmiss(fromConversion.rateTime);
            }
        }

        for (int i = 0; i < fromData.rowCount; i++) {
            double converted = 0;
            fromData.frames[i].jpyPipsText = "—";
            fromData.frames[i].jpyPipsTooltip = tooltip;
            if (fromData.frames[i].row.hasPointPipsDiff
                    && fromConversion.convert(fromData.frames[i].row.pointPipsDiff, converted)) {
                fromData.frames[i].jpyPipsText = DoubleToString(converted, 1) + " pips";
            }
        }
    }
};

#endif
