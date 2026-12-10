//+------------------------------------------------------------------+
//|                            ZigZagElliotLiveComparisonBuilder.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotLivePanelBuilder.mqh>

/**
 * 既存判定が生成した補正分析から、元・補正後のパネルを同時点の値で構築する。
 * エントリー成否に依存せず、追加分析・回数加算・DB保存は行わない。
 */
class ZigZagElliotLiveComparisonBuilder {
public:
    /**
     * 戦略の次回分析前に表示値をコピーし、分析への参照を残さない。
     */
    static void build(ElliotAll *fromOriginal, ExpertAdvisorMTF_3in3 *fromStrategy,
            const ZigZagElliotConfig &fromConfig, const JpyPipConversion &fromConversion,
            ElliotPanelComparisonData &fromData) {
        fromData.clear();
        if (fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded || fromOriginal.elliotCurrent == NULL
                || fromStrategy == NULL) {
            return;
        }

        fromData.symbolName = fromOriginal.marketContext.symbolName;
        fromData.timeFrame = fromOriginal.marketContext.timeFrame;
        fromData.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        if (fromStrategy.isJudgmentPreparationPending()) {
            fromData.reason = "補正分析が準備待ち、または完了していません。";
            return;
        }

        ElliotAll *corrected = fromStrategy.getJudgmentElliotAll();
        ENUM_TIMEFRAMES correctionTimeFrame = fromStrategy.getCorrectionTimeFrame();
        if (corrected == fromOriginal) {
            fromData.reason = "今回は補正なし。元の波動で判定しています。";
            return;
        }

        if (corrected == NULL || correctionTimeFrame == PERIOD_CURRENT) {
            fromData.reason = "今回は補正対象外、または補正結果が判定に採用されませんでした。";
            string reason = fromStrategy.getJudgmentAnalysisRejectReason();
            if (reason != "") {
                fromData.reason += " / " + reason;
            }

            return;
        }

        if (!corrected.isAnalysisSucceeded || corrected.elliotCurrent == NULL || fromData.barTime <= 0
                || corrected.marketContext.symbolName != fromData.symbolName
                || corrected.marketContext.timeFrame != fromData.timeFrame
                || corrected.elliotCurrent.currentOhlcBarTime != fromData.barTime
                || fromOriginal.tradeTimeInfo.serverTime <= 0
                || corrected.tradeTimeInfo.serverTime != fromOriginal.tradeTimeInfo.serverTime) {
            fromData.reason = "比較する分析の時刻・銘柄などが不一致、または分析が未完了です。";
            return;
        }

        if (!ZigZagElliotLivePanelBuilder::build(fromOriginal, fromOriginal.currencyStrengthExecutionInfo,
                fromConfig, fromOriginal.marketContext.timeFrame, fromConversion, fromData.original)
                || !ZigZagElliotLivePanelBuilder::build(corrected, fromOriginal.currencyStrengthExecutionInfo,
                    fromConfig, fromOriginal.marketContext.timeFrame, fromConversion, fromData.corrected)) {
            fromData.original.clear();
            fromData.corrected.clear();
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

        string before = "SELL";
        string after = "SELL";
        if (originalFrame.isBuy) {
            before = "BUY";
        }
        if (correctedFrame.isBuy) {
            after = "BUY";
        }

        fromData.reason = originalFrame.marketContext.timeFrameLabel + " " + before + " → " + after + " 補正";
        fromData.original.title = "元分析（判定時）";
        fromData.corrected.title = "補正後（判定時）";
        fromData.original.metadata = fromData.reason + " / " + fromData.original.metadata;
        fromData.corrected.metadata = fromData.reason + " / " + fromData.corrected.metadata;
        string hint = "判定時の比較 / 同じ時点の元・補正後 / 最新へ：最新の通常分析 / 補正後表示はENTRY成立を意味しません";
        fromData.original.hint = hint;
        fromData.corrected.hint = hint;
        fromData.available = true;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_LIVE_COMPARISON_BUILDER_MQH
