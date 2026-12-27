//+------------------------------------------------------------------+
//|                                     ElliotPanelRowAppearance.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_ROW_APPEARANCE_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_ROW_APPEARANCE_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableLayout.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 現在・保存の波動一覧で共通の行背景、時間足の文字色と説明を決める。
 */
class ElliotPanelRowAppearance {
public:
    /**
     * 行ごとに既定色と値動きを設定し、比較できる対象足だけ補正情報を加える。
     */
    static void apply(const ElliotPanelData &fromData, const int fromIndex, const bool fromSelected,
            const bool fromHasComparison, const ElliotPanelComparisonData &fromComparison,
            const bool fromShowCorrected, ElliotTableLayout &fromLayout) {
        int timeFrame = fromData.frames[fromIndex].timeFrame;
        bool target = fromHasComparison && fromComparison.isCorrectionTarget(timeFrame);
        fromLayout.backgroundColor = resolveRowColor(fromIndex, fromSelected, target, fromShowCorrected);
        fromLayout.timeFrameColor = clrNONE;
        fromLayout.tooltips[0] = buildMovementTooltip(fromData.frames[fromIndex], fromData.digits);
        if (!target) {
            return;
        }

        fromLayout.timeFrameColor = clrOrange;
        if (fromSelected && fromShowCorrected) {
            fromLayout.timeFrameColor = clrWhite;
        }

        fromLayout.tooltips[0] = buildCorrectionTooltip(fromData.frames[fromIndex], fromComparison)
            + "\n" + fromLayout.tooltips[0] + "\n" + fromComparison.reason;
    }

private:
    /**
     * 補正対象は元波動を灰色、補正後を橙色で示し、選択時はそれぞれ明るくする。
     */
    static color resolveRowColor(const int fromIndex, const bool fromSelected, const bool fromTarget,
            const bool fromShowCorrected) {
        if (fromTarget && !fromShowCorrected) {
            if (fromSelected) {
                return C'67,70,76';
            }

            return C'48,50,55';
        }

        if (fromTarget) {
            if (fromSelected) {
                return C'99,73,29';
            }

            return C'77,57,22';
        }

        if (fromSelected) {
            return C'42,59,83';
        }

        if (fromIndex % 2 == 1) {
            return C'31,38,49';
        }

        return C'25,31,41';
    }

    /**
     * 比較時点の時間足から売買方向を取得する。表示行の絞り込みに影響されない。
     */
    static string getDirection(const ElliotPanelData &fromData, const int fromTimeFrame) {
        int index = fromData.findFrameIndex(fromTimeFrame);
        if (index < 0) {
            return "未記録";
        }

        return ElliotTableFormatter::cellText(fromData.frames[index].row, 1, fromData.digits);
    }

    /**
     * 補正対象ごとに当該足の方向変化と、元の判定足の基準方向を示す。
     */
    static string buildCorrectionTooltip(const ElliotPanelFrame &fromFrame, const ElliotPanelComparisonData &fromComparison) {
        string label = "【1足補正】";
        string targets = TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)fromComparison.correctionTimeFrame);
        if (fromComparison.isDoubleCorrection()) {
            label = "【2足補正】";
            targets += "・" + TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)fromComparison.secondCorrectionTimeFrame);
        }

        return fromFrame.row.timeFrameLabel + label + "\n補正対象　" + targets
            + "\n補正前　　" + getDirection(fromComparison.original, fromFrame.timeFrame)
            + "\n補正後　　" + getDirection(fromComparison.corrected, fromFrame.timeFrame)
            + "\n基準方向　" + getDirection(fromComparison.original, fromComparison.timeFrame);
    }

    /**
     * 時間足の説明に値動きとその詳細を加える。
     */
    static string buildMovementTooltip(const ElliotPanelFrame &fromFrame, const int fromDigits) {
        string text = "時間足：" + fromFrame.row.timeFrameLabel + "\n値動き："
            + ElliotTableFormatter::cellText(fromFrame.row, 3, fromDigits);
        if (fromFrame.movementTooltip != "") {
            text += "\n" + fromFrame.movementTooltip;
        }

        return text;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_ROW_APPEARANCE_MQH
