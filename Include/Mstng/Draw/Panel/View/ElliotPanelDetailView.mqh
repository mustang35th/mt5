//+------------------------------------------------------------------+
//|                                        ElliotPanelDetailView.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_DETAIL_VIEW_MQH
#define MSTNG_ELLIOT_PANEL_DETAIL_VIEW_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 選択した時間足の波動詳細・親波比較・追加指標を現在表示と保存表示で共通描画する。
 * 項目番号をオブジェクト名に使用し、表示位置とは独立して維持する。
 */
class ElliotPanelDetailView {
public:
    /**
     * 波動詳細パネルに選択した時間足を表示する。現在・保存とも値幅の次にJPY換算を追加する。
     */
    void drawDetails(const ElliotPanelFrame &fromFrame, const int fromDigits, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements) {
        fromElements.drawText("DetailTitle", "波動詳細パネル｜" + fromFrame.row.timeFrameLabel,
            fromLayout.contentLeft, fromLayout.detailTop, 244, 11, clrWhiteSmoke);
        fromElements.drawText("DetailMovement", "値動き：" + ElliotTableFormatter::cellText(fromFrame.row, 3, fromDigits),
            fromLayout.contentLeft + 250, fromLayout.detailTop, fromLayout.contentWidth - 250,
            10, clrSilver, fromFrame.movementTooltip);
        if (fromLayout.parentComparisonHeight > 0) {
            this.drawParentComparison(fromFrame, fromDigits, fromLayout, fromElements);
        }

        string labels[] = {"主波", "副次波", "元波", "確定状態", "補完状態", "前推進波の副",
            "F", "FE", "値幅", "ポイント価格", "ポイント時刻", "波動方向", "JPY換算"};
        for (int i = 0; i < fromLayout.detailCount; i++) {
            int position = detailPosition(i, fromLayout.detailCount);
            string value = detailValue(fromFrame, i, fromDigits);
            string tooltip = labels[i] + ": " + value;
            if (i == 12) {
                tooltip = fromFrame.jpyPipsTooltip;
            }

            color valueColor = clrWhiteSmoke;
            if ((i == 8 || i == 12) && fromFrame.row.rangeWarningText != "") {
                tooltip += "\n" + fromFrame.row.rangeWarningText;
                if (fromFrame.row.rangeWarning) {
                    valueColor = clrYellow;
                }
            }

            fromElements.drawText("DetailLabel" + IntegerToString(i), labels[i], fromLayout.getDetailLeft(position),
                fromLayout.getDetailRowTop(position), 100, 10, clrSilver, tooltip);
            fromElements.drawText("DetailValue" + IntegerToString(i), value, fromLayout.getDetailValueLeft(position),
                fromLayout.getDetailRowTop(position), fromLayout.getDetailValueWidth(), 10, valueColor, tooltip);
        }
    }

    /**
     * 追加オシレーターを選択行の詳細末尾へ表示する。
     */
    void drawExtras(const ElliotPanelFrame &fromFrame, const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements) {
        fromElements.drawText("ExtraTitle", "追加指標", fromLayout.contentLeft, fromLayout.extrasTop,
            fromLayout.contentWidth, 10, clrWhiteSmoke);
        for (int i = 0; i < fromLayout.extraCount; i++) {
            fromElements.drawText("ExtraLabel" + IntegerToString(i), fromFrame.extraLabels[i],
                fromLayout.getDetailLeft(i), fromLayout.getExtraRowTop(i), 100, 10, clrSilver);
            fromElements.drawText("ExtraValue" + IntegerToString(i), fromFrame.extraValues[i],
                fromLayout.getDetailValueLeft(i), fromLayout.getExtraRowTop(i),
                fromLayout.getDetailValueWidth(), 10, fromFrame.extraColors[i]);
        }
    }

private:
    /**
     * 13項目表示ではJPY換算を値幅の直後へ移動し、価格以降を1枠ずらす。
     */
    static int detailPosition(const int fromIndex, const int fromCount) {
        if (fromCount != 13 || fromIndex < 9) {
            return fromIndex;
        }

        if (fromIndex == 12) {
            return 9;
        }

        return fromIndex + 1;
    }

    /**
     * 親区間と従来の最新ポイント値を別行で表示する。
     * 最新点のF/FEは従来の元ポイント列の値であり、副次波列で再計算した比率とは区別する。
     */
    void drawParentComparison(const ElliotPanelFrame &fromFrame, const int fromDigits,
            const ElliotPanelLayout &fromLayout,
            ElliotPanelElements &fromElements) {
        string tooltip = ElliotTableFormatter::parentTooltip(fromFrame.row, fromDigits);
        string summary = ElliotTableFormatter::parentSummaryText(fromFrame.row);
        if (!fromFrame.row.hasParentWave) {
            summary = ElliotTableFormatter::parentGroupText(fromFrame.row, 0);
            tooltip = "同じ時間足の親波：" + summary;
        }

        color parentColor = clrSilver;
        if (fromFrame.row.hasParentWave) {
            tooltip += "\n起点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.row.parentStartTime)
                + "\n終点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.row.parentEndTime);
            if (fromFrame.row.parentIsUptrend == 1) {
                parentColor = clrAqua;
            } else if (fromFrame.row.parentIsUptrend == 0) {
                parentColor = clrHotPink;
            }
        }

        fromElements.drawText("ParentComparison", "親波    " + summary,
            fromLayout.contentLeft, fromLayout.detailTop + 24, fromLayout.contentWidth, 10, parentColor, tooltip);
        string latest = "最新点  " + fromFrame.row.mainWave;
        if (StringLen(fromFrame.row.subWave) > 0) {
            latest += "." + fromFrame.row.subWave;
        }

        latest += "  " + ElliotTableFormatter::elliotCellText(fromFrame.row, 7, fromDigits)
            + "  /  " + ElliotTableFormatter::elliotCellText(fromFrame.row, 8, fromDigits);
        fromElements.drawText("LatestComparison", latest, fromLayout.contentLeft, fromLayout.detailTop + 46,
            fromLayout.contentWidth, 10, clrWhiteSmoke,
            "従来の最新ポイント値。F/FEは元ポイント列の基準、値幅は直前ポイントとの差。\n" + latest);
    }

    /**
     * 保存の欠損と取得済みゼロを区別して詳細値を整形する。
     */
    static string detailValue(const ElliotPanelFrame &fromFrame, const int fromIndex, const int fromDigits) {
        if (fromIndex == 12) {
            return fromFrame.jpyPipsText;
        }

        if (!fromFrame.row.hasData) {
            return "未記録";
        }

        if (fromIndex == 0) {
            return recordedText(fromFrame.row.mainWave);
        }
        if (fromIndex == 1) {
            if (StringLen(fromFrame.row.subWave) == 0) {
                return "なし";
            }

            return fromFrame.row.subWave;
        }
        if (fromIndex == 2) {
            return recordedText(fromFrame.row.originalWave);
        }
        if (fromIndex == 3) {
            return stateText(fromFrame.row.isConfirmed, "確定", "未確定");
        }
        if (fromIndex == 4) {
            return stateText(fromFrame.row.isAdded, "補完 ★", "通常");
        }
        if (fromIndex == 5) {
            if (fromFrame.row.previousMotiveSubElliotIndex < 0) {
                return "未記録";
            }
            if (fromFrame.row.previousMotiveSubElliotIndex == 0) {
                return "なし";
            }

            return IntegerToString(fromFrame.row.previousMotiveSubElliotIndex) + "副";
        }
        if (fromIndex == 6) {
            return numberText(fromFrame.row.pointFibonacciPercent, fromFrame.row.hasPointFibonacciPercent, 1, "%");
        }
        if (fromIndex == 7) {
            return numberText(fromFrame.row.pointFibonacciExpansionPercent,
                fromFrame.row.hasPointFibonacciExpansionPercent, 1, "%");
        }
        if (fromIndex == 8) {
            return numberText(fromFrame.row.pointPipsDiff, fromFrame.row.hasPointPipsDiff, 1, " pips");
        }
        if (fromIndex == 9) {
            return numberText(fromFrame.row.pointRate, fromFrame.row.hasPointRate, fromDigits, "");
        }
        if (fromIndex == 10) {
            if (fromFrame.pointJstTime > 0) {
                return "JST " + TimeUtil::formatYyyymmddhhmiss(fromFrame.pointJstTime);
            }
            if (fromFrame.pointTime > 0) {
                return "SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.pointTime);
            }

            return "未記録";
        }
        if (fromIndex == 11) {
            return stateText(fromFrame.row.isUptrend, "上昇 ▲", "下降 ▼");
        }

        return "";
    }

    /**
     * 未取得状態を維持した数値を返す。
     */
    static string numberText(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix) {
        if (!fromHasValue) {
            return "未記録";
        }

        return DoubleToString(fromValue, fromDigits) + fromSuffix;
    }

    /**
     * 空または未設定のラベルを未記録へ変換する。
     */
    static string recordedText(const string fromText) {
        if (StringLen(fromText) == 0) {
            return "未記録";
        }

        return fromText;
    }

    /**
     * 三状態のフラグを表示名へ変換する。
     */
    static string stateText(const int fromValue, const string fromTrue, const string fromFalse) {
        if (fromValue == 1) {
            return fromTrue;
        }
        if (fromValue == 0) {
            return fromFalse;
        }

        return "未記録";
    }
};

#endif // MSTNG_ELLIOT_PANEL_DETAIL_VIEW_MQH
