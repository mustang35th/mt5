//+------------------------------------------------------------------+
//|                            ZigZagElliotLiveComparisonBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH

#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ElliotCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ZigZagElliotLivePanelBuilder.mqh>

/**
 * 既存判定が生成した補正分析から、元・補正後のパネルを同時点の値で構築する。
 * エントリー成否に依存せず、追加分析・回数加算・DB保存は行わない。
 */
class ZigZagElliotLiveComparisonBuilder {
public:
    /**
     * 戦略の次回分析前に表示値をコピーし、分析への参照を残さない。
     */
    static void build(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            const ZigZagElliotConfig &fromConfig, const JpyPipConversion &fromConversion,
            ElliotPanelComparisonData &fromData) {
        fromData.clear();
        if (!ElliotCorrectionValidator::isReady(fromOriginal)) {
            return;
        }

        fromData.symbolName = fromOriginal.marketContext.symbolName;
        fromData.timeFrame = fromOriginal.marketContext.timeFrame;
        fromData.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        if (fromJudgment.pending) {
            fromData.reason = "補正分析が準備待ち、または完了していません。";

            return;
        }

        ElliotAll *corrected = fromJudgment.selected;
        ENUM_TIMEFRAMES correctionTimeFrame = fromJudgment.correctionTimeFrame;
        if (!canCompare(fromOriginal, corrected, correctionTimeFrame, fromJudgment.rejectReason, fromData)) {
            return;
        }

        if (!ZigZagElliotLivePanelBuilder::buildPair(fromOriginal, corrected, fromConfig, fromConversion, fromData)) {
            fromData.reason = "補正前後の波動を表示するための情報が不足しています。";

            return;
        }

        Elliot *originalFrame = fromOriginal.getElliot(correctionTimeFrame);
        Elliot *correctedFrame = corrected.getElliot(correctionTimeFrame);
        if (originalFrame == NULL || correctedFrame == NULL) {
            fromData.original.clear();
            fromData.corrected.clear();
            fromData.reason = "補正した時間足の波動情報が不足しています。";

            return;
        }

        applyLabels(originalFrame, correctedFrame, fromData);
        fromData.available = true;
    }

private:
    /**
     * 補正の採否と判定時点を確認し、比較できない場合はその理由を残す。
     */
    static bool canCompare(ElliotAll *fromOriginal, ElliotAll *fromCorrected,
            const ENUM_TIMEFRAMES fromCorrectionTimeFrame, const string fromRejectReason,
            ElliotPanelComparisonData &fromData) {
        if (fromCorrected == fromOriginal) {
            fromData.reason = "今回は補正なし。元の波動で判定しています。";

            return false;
        }

        if (fromCorrected == NULL || fromCorrectionTimeFrame == PERIOD_CURRENT) {
            fromData.reason = "今回は補正対象外、または補正結果が判定に採用されませんでした。";
            string reason = fromRejectReason;
            if (reason != "") {
                fromData.reason += " / " + reason;
            }

            return false;
        }

        if (!ElliotCorrectionValidator::matchesEvaluation(fromOriginal, fromCorrected, fromData)) {
            fromData.reason = "比較する分析の時刻・銘柄などが不一致、または分析が未完了です。";

            return false;
        }

        return true;
    }

    /**
     * 補正前後の売買方向を同じ表記にする。
     */
    static string directionText(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }

    /**
     * 両方の波動情報が揃った比較にタイトル・補正方向・操作案内を付ける。
     */
    static void applyLabels(Elliot *fromOriginalFrame, Elliot *fromCorrectedFrame,
            ElliotPanelComparisonData &fromData) {
        fromData.reason = fromOriginalFrame.marketContext.timeFrameLabel + " "
            + directionText(fromOriginalFrame.isBuy) + " → " + directionText(fromCorrectedFrame.isBuy) + " 補正";
        fromData.original.title = "元分析（判定時）";
        fromData.corrected.title = "補正後（判定時）";
        fromData.original.metadata = fromData.reason + " / " + fromData.original.metadata;
        fromData.corrected.metadata = fromData.reason + " / " + fromData.corrected.metadata;
        string hint = "判定時の比較 / 同じ時点の元・補正後 / 最新へ：最新の通常分析 / 補正後表示はENTRY成立を意味しません";
        fromData.original.hint = hint;
        fromData.corrected.hint = hint;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
