//+------------------------------------------------------------------+
//|                             ElliotPanelH1RangeWarningAdapter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_H1_RANGE_WARNING_ADAPTER_MQH
#define MSTNG_ELLIOT_PANEL_H1_RANGE_WARNING_ADAPTER_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>

/**
 * 注意の取得元を明記し、H1の値幅セルと詳細へ同じ判定結果を渡す。
 */
class ElliotPanelH1RangeWarningAdapter {
public:
    /**
     * 保存は記録済み判定、現在は今回の分析を使用する。比較用の元分析へ採用値の色を付けない。
     */
    static void apply(const H1RangeWarning &fromWarning, const bool fromSaved,
            const bool fromOriginalComparison, ElliotPanelData &fromData) {
        applyRemaining(fromWarning, fromSaved, fromOriginalComparison, fromData);
        string source = "現在分析 / ";
        if (fromSaved) {
            source = "保存時・採用分析 / ";
        }

        string text = source + fromWarning.text();
        string summary = text;
        int lineEnd = StringFind(summary, "\n");
        if (lineEnd >= 0) {
            summary = StringSubstr(summary, 0, lineEnd);
        }

        if (fromWarning.status == "WARN" || fromWarning.status == "UNKNOWN") {
            if (fromData.status != "") {
                fromData.status += " / ";
            }

            fromData.status += summary;
        }

        for (int i = 0; i < fromData.rowCount; i++) {
            if (fromData.frames[i].timeFrame != PERIOD_H1) {
                continue;
            }

            // 親区間の注意で、区間の異なる最新ポイント値幅・JPY換算セルを着色しない。
            fromData.frames[i].row.rangeWarning = fromWarning.status == "WARN" && !fromOriginalComparison
                && fromWarning.mode == H1_RANGE_WARNING_FIXED_JPY;
            fromData.frames[i].row.rangeWarningText = text;
            fromData.frames[i].jpyPipsTooltip += "\n" + text;
            int index = fromData.frames[i].extraCount;
            if (index < 8) {
                fromData.frames[i].extraLabels[index] = "H1値幅注意";
                fromData.frames[i].extraValues[index] = summary;
                fromData.frames[i].extraColors[index] = clrSilver;
                if (fromWarning.status == "WARN") {
                    fromData.frames[i].extraColors[index] = clrYellow;
                }

                fromData.frames[i].extraCount++;
            }
        }
    }

private:
    /**
     * 保存済みまたは現在分析の注意データから、同じ単位の閾値差だけを計算する。
     * 統計の再取得や保存値の再評価は行わず、無効・OFF・未記録は比較不能のまま残す。
     */
    static void applyRemaining(const H1RangeWarning &fromWarning, const bool fromSaved,
            const bool fromOriginalComparison, ElliotPanelData &fromData) {
        string source = "現在";
        if (fromSaved) {
            source = "保存";
        }

        fromData.h1RangeTargetText = source + " H1";
        fromData.h1RangeValueText = "—";
        fromData.h1RangeThresholdText = "—";
        fromData.h1RangeRemainingText = "—";
        fromData.h1RangeRemainingColor = clrSilver;
        fromData.h1RangeRemainingTooltip = source + " / " + fromWarning.text();
        if (fromSaved) {
            fromData.h1RangeRemainingTooltip += "\n保存時・採用分析の値幅と閾値を使用。現在の設定・統計では補完しません。";
        }
        if (fromOriginalComparison) {
            fromData.h1RangeRemainingTooltip += "\n波動一覧は補正前の比較用ですが、この欄は保存された採用分析の値です。";
        }

        if (!fromWarning.enabled || (fromWarning.status != "CLEAR" && fromWarning.status != "WARN")
                || !MathIsValidNumber(fromWarning.threshold) || fromWarning.threshold <= 0.0
                || fromWarning.threshold == EMPTY_VALUE) {
            return;
        }

        double value = fromWarning.pips;
        string unit = "p";
        string mode = fromWarning.modeText();
        string scope = "親全体・元通貨pips";
        if (fromWarning.mode == H1_RANGE_WARNING_FIXED_JPY) {
            if (!fromWarning.hasJpyPips) {
                return;
            }

            value = fromWarning.jpyPips;
            unit = " JPYp";
            mode = "固定";
            scope = "最新点間・JPY換算（親全体ではありません）";
            fromData.h1RangeTargetText += "区間";
        } else {
            if (fromWarning.mode < H1_RANGE_WARNING_P50 || fromWarning.mode > H1_RANGE_WARNING_P90
                    || !fromWarning.hasPips || fromWarning.sampleCount <= 0
                    || (fromWarning.parentWaveIndex != 1 && fromWarning.parentWaveIndex != 3
                        && fromWarning.parentWaveIndex != 5)) {
                return;
            }

            fromData.h1RangeTargetText += "親" + IntegerToString(fromWarning.parentWaveIndex);
        }

        if (!MathIsValidNumber(value) || value < 0.0 || value == EMPTY_VALUE) {
            return;
        }

        double remaining = fromWarning.threshold - value;
        fromData.h1RangeValueText = DoubleToString(value, 1) + unit;
        fromData.h1RangeThresholdText = mode + " " + DoubleToString(fromWarning.threshold, 1) + unit;
        fromData.h1RangeRemainingColor = clrWhiteSmoke;
        if (MathAbs(remaining) <= 0.000000001) {
            fromData.h1RangeRemainingText = "到達 0.0" + unit;
            fromData.h1RangeRemainingColor = clrYellow;
        } else {
            string amount = DoubleToString(MathAbs(remaining), 1) + unit;
            if (MathAbs(remaining) < 0.05) {
                amount = "0.1" + unit + "未満";
            }

            fromData.h1RangeRemainingText = "あと" + amount;
            if (remaining < 0.0) {
                fromData.h1RangeRemainingText = "超過" + amount;
                fromData.h1RangeRemainingColor = clrYellow;
            }
        }

        // 共通描画の159文字制限内で取得元・式・意味を先に読める順にする。
        string provenance = "現在分析";
        if (fromSaved) {
            provenance = "保存時・採用分析（補完なし）";
        }
        if (fromOriginalComparison) {
            provenance += " / 一覧は補正前";
        }

        fromData.h1RangeRemainingTooltip = provenance + "\n閾値差 = 閾値 − H1値幅："
            + fromData.h1RangeThresholdText + " − " + fromData.h1RangeValueText + " → " + fromData.h1RangeRemainingText
            + "\n今後伸びる値幅の予測ではなく、設定閾値との差です。"
            + "\n" + scope + "。到達色は売買方向によらず表示。";
    }
};

#endif
