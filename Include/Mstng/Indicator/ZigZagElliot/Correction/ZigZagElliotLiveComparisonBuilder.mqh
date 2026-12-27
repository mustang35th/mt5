//+------------------------------------------------------------------+
//|                            ZigZagElliotLiveComparisonBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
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
        if (!prepareComparison(fromOriginal, fromJudgment, fromData)) {
            return;
        }

        ElliotAll *corrected = fromJudgment.selected;
        if (!ZigZagElliotLivePanelBuilder::buildPair(fromOriginal, corrected, fromConfig, fromConversion, fromData)) {
            fromData.reason = "補正前後の波動を表示するための情報が不足しています。";

            return;
        }

        completeComparison(fromOriginal, corrected, fromJudgment.correctionTimeFrame, fromData);
    }

private:
    /**
     * 前回の比較を破棄し、表示対象の銘柄・時間足・足時刻を設定して補正の採否を確認する。
     */
    static bool prepareComparison(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            ElliotPanelComparisonData &fromData) {
        fromData.clear();
        if (!ElliotCorrectionValidator::isReady(fromOriginal)) {
            return false;
        }

        fromData.symbolName = fromOriginal.marketContext.symbolName;
        fromData.timeFrame = fromOriginal.marketContext.timeFrame;
        fromData.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        if (fromJudgment.pending) {
            fromData.reason = "補正分析が準備待ち、または完了していません。";

            return false;
        }

        return canCompare(fromOriginal, fromJudgment.selected, fromJudgment.correctionTimeFrame,
            fromJudgment.rejectReason, fromData);
    }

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
     * 補正対象の波動が両方にある場合だけ比較を有効にし、欠けていれば両パネルを空にする。
     */
    static void completeComparison(ElliotAll *fromOriginal, ElliotAll *fromCorrected,
            const ENUM_TIMEFRAMES fromCorrectionTimeFrame, ElliotPanelComparisonData &fromData) {
        Elliot *originalFrame = fromOriginal.getElliot(fromCorrectionTimeFrame);
        Elliot *correctedFrame = fromCorrected.getElliot(fromCorrectionTimeFrame);
        if (originalFrame == NULL || correctedFrame == NULL) {
            fromData.original.clear();
            fromData.corrected.clear();
            fromData.reason = "補正した時間足の波動情報が不足しています。";

            return;
        }

        applyLabels(originalFrame, correctedFrame, fromCorrected.secondCorrectionTimeFrame, fromData);
        fromData.available = true;
    }

    /**
     * 両方の波動情報が揃った比較にタイトル・補正方向・操作案内を付ける。
     */
    static void applyLabels(Elliot *fromOriginalFrame, Elliot *fromCorrectedFrame,
            const ENUM_TIMEFRAMES fromSecond, ElliotPanelComparisonData &fromData) {
        fromData.correctionTimeFrame = fromOriginalFrame.marketContext.timeFrame;
        fromData.secondCorrectionTimeFrame = fromSecond;
        string targets = AlertCorrectionTimeFrame::label(fromOriginalFrame.marketContext.timeFrame, fromSecond);
        fromData.reason = targets + " "
            + ElliotTableFormatter::directionChangeText(fromOriginalFrame.isBuy, fromCorrectedFrame.isBuy) + " 補正";
        if (fromCorrectedFrame.isBuy) {
            fromData.chartLabel = targets + " ▼→▲";
        } else {
            fromData.chartLabel = targets + " ▲→▼";
        }

        fromData.original.title = "元分析（判定時）";
        fromData.corrected.title = "補正後（判定時）";
        fromData.original.metadata = fromData.reason + " / " + fromData.original.metadata;
        fromData.corrected.metadata = fromData.reason + " / " + fromData.corrected.metadata;
        string hint = "判定時の比較 / 同じ時点の元・補正後 / 最新へ：補正後優先（チャート連動） / 補正後表示はENTRY成立を意味しません";
        fromData.original.hint = hint;
        fromData.corrected.hint = hint;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
