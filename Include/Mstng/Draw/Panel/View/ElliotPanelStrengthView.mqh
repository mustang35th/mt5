//+------------------------------------------------------------------+
//|                                      ElliotPanelStrengthView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_STRENGTH_VIEW_MQH
#define MSTNG_ELLIOT_PANEL_STRENGTH_VIEW_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPeriodData.mqh>

/**
 * 現在・保存の波動パネルに通貨強弱を描画する。
 * 順位の取得や再計算は行わず、渡された値と取得状態だけを使用する。
 */
class ElliotPanelStrengthView {
public:
    /**
     * 通貨強弱パネルに取得元と長中期・中短期の保存値または現在値を描画する。
     */
    void drawStrength(const ElliotPanelStrength &fromStrength, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements) {
        string title = "通貨強弱パネル";
        if (fromStrength.title != "") {
            title += "｜" + fromStrength.title;
        }

        fromElements.drawText("StrengthTitle", title, fromLayout.contentLeft, fromLayout.strengthTop,
            fromLayout.contentWidth, 10, clrWhiteSmoke, title + "\n" + fromStrength.tooltip);
        string status = fromStrength.status;
        if (!fromStrength.enabled) {
            status = "通貨強弱OFF";
        }
        if (status != "取得済み" && StringLen(status) > 0) {
            fromElements.drawText("StrengthStatus", status, fromLayout.contentLeft, fromLayout.getStrengthStatusTop(),
                fromLayout.contentWidth, 10, clrSilver, fromStrength.tooltip);

            return;
        }

        string headers[] = {"期間", fromStrength.baseCurrency, fromStrength.quoteCurrency, "順位差", "前M5比"};
        for (int i = 0; i < 5; i++) {
            fromElements.drawText("StrengthHeader" + IntegerToString(i), headers[i],
                fromLayout.getStrengthLeft(i), fromLayout.getStrengthHeaderTop(), fromLayout.getStrengthTextWidth(), 9, clrSilver);
        }

        this.drawStrengthRow(fromStrength.longMedium, "長中期", "LongMedium",
            fromLayout.getStrengthRowTop(0), fromLayout, fromElements);
        this.drawStrengthRow(fromStrength.mediumShort, "中短期", "MediumShort",
            fromLayout.getStrengthRowTop(1), fromLayout, fromElements);
    }

private:
    /**
     * 順位差と前M5比を独立した色で表示する。
     */
    void drawStrengthRow(const CurrencyStrengthPeriodData &fromPeriod, const string fromTitle,
            const string fromKey, const int fromTop, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements) {
        string values[5];
        values[0] = fromTitle;
        values[1] = "未記録";
        values[2] = "未記録";
        values[3] = "未記録";
        values[4] = "未記録";
        if (fromPeriod.valid) {
            values[1] = IntegerToString(fromPeriod.baseRank) + "位";
            values[2] = IntegerToString(fromPeriod.quoteRank) + "位";
            values[3] = StringFormat("%+d", fromPeriod.gap);
            values[4] = "比較なし";
            if (fromPeriod.comparable) {
                values[4] = "→ 0";
                if (fromPeriod.delta > 0) {
                    values[4] = StringFormat("↑ +%d", fromPeriod.delta);
                } else if (fromPeriod.delta < 0) {
                    values[4] = StringFormat("↓ %d", fromPeriod.delta);
                }
            }
        }

        for (int i = 0; i < 5; i++) {
            color textColor = clrWhiteSmoke;
            if (!fromPeriod.valid && i > 0) {
                textColor = clrSilver;
            }
            if (i == 3) {
                textColor = strengthColor(fromPeriod.gap, fromPeriod.valid);
            }
            if (i == 4) {
                textColor = strengthColor(fromPeriod.delta, fromPeriod.valid && fromPeriod.comparable);
            }

            fromElements.drawText("Strength" + fromKey + IntegerToString(i), values[i],
                fromLayout.getStrengthLeft(i), fromTop, fromLayout.getStrengthTextWidth(), 10, textColor);
        }
    }

    /**
     * 順位差・増減の正負と欠損を色へ変換する。
     */
    static color strengthColor(const int fromValue, const bool fromValid) {
        if (!fromValid) {
            return clrSilver;
        }
        if (fromValue > 0) {
            return clrAqua;
        }
        if (fromValue < 0) {
            return clrHotPink;
        }

        return clrWhite;
    }
};

#endif // MSTNG_ELLIOT_PANEL_STRENGTH_VIEW_MQH
