#ifndef MSTNG_ELLIOT_PANEL_JPY_ADAPTER_MQH
#define MSTNG_ELLIOT_PANEL_JPY_ADAPTER_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Draw\ElliotPanelData.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 共通保存パネルへJPY換算pipsを設定する。保存値だけを使用する。
 */
class ElliotPanelJpyAdapter {
public:
    /**
     * 全時間足へ同じ保存時レートを適用し、換算根拠をツールチップへ渡す。
     */
    static void apply(const JpyPipConversion &fromConversion, ElliotPanelData &fromData) {
        string tooltip = "JPY換算：未記録";
        if (fromConversion.status == "UNAVAILABLE") {
            tooltip = "JPY換算：保存時にレート取得不可";
        } else if (fromConversion.status != "UNRECORDED" && !fromConversion.isValid()) {
            tooltip = "JPY換算：保存値不正";
        } else if (fromConversion.isValid()) {
            tooltip = "JPY換算pips（1 JPY pip = 0.01円）\n決済通貨→JPY："
                + DoubleToString(fromConversion.rate, 8) + "\n取得元：" + fromConversion.symbolName;
            if (fromConversion.status == "DIRECT_BID") {
                tooltip += " Bid";
            } else if (fromConversion.status == "INVERSE_ASK") {
                tooltip += " Askの逆数";
            } else {
                tooltip += " 固定換算";
            }

            tooltip += "\n保存取得 SRV " + TimeUtil::formatYyyymmddhhmiss(fromConversion.capturedTime);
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
