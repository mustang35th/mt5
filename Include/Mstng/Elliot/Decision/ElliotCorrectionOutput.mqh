//+------------------------------------------------------------------+
//|                                       ElliotCorrectionOutput.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CORRECTION_OUTPUT_MQH
#define MSTNG_ELLIOT_CORRECTION_OUTPUT_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>

/**
 * 補正メールとアラート保存で、元分析と採用結果の組み合わせを検査する。
 */
class ElliotCorrectionOutput {
public:
    /**
     * メールはM1を扱わない。保存時だけ価格・足時刻と分析の独立性も検査する。
     */
    static bool matches(ElliotAll *fromOriginal, ElliotAll *fromJudgment,
            const ENUM_TIMEFRAMES fromFirst, const string fromText, const bool fromSnapshot) {
        if (fromOriginal == NULL || fromJudgment == NULL || fromOriginal == fromJudgment
                || !fromOriginal.isAnalysisSucceeded || !fromJudgment.isAnalysisSucceeded || fromText == ""
                || fromOriginal.marketContext.symbolName == ""
                || fromOriginal.marketContext.symbolName != fromJudgment.marketContext.symbolName
                || fromOriginal.marketContext.timeFrame != fromJudgment.marketContext.timeFrame
                || fromOriginal.tradeTimeInfo.serverTime != fromJudgment.tradeTimeInfo.serverTime
                || fromOriginal.tradeTimeInfo.jstTime != fromJudgment.tradeTimeInfo.jstTime) {
            return false;
        }

        if (fromSnapshot && (fromOriginal.todayRate.bid != fromJudgment.todayRate.bid
                || fromOriginal.todayRate.ask != fromJudgment.todayRate.ask)) {
            return false;
        }

        ENUM_TIMEFRAMES current = fromOriginal.marketContext.timeFrame;
        ENUM_TIMEFRAMES second = fromJudgment.secondCorrectionTimeFrame;
        int count = ElliotTimeFrameRange::correctionCount(current);
        if ((!fromSnapshot && current == PERIOD_M1) || !AlertCorrectionTimeFrame::isAllowed(current, fromFirst)
                || second != AlertCorrectionTimeFrame::secondFromText(current, fromFirst, fromText)
                || fromOriginal.elliotList.Total() != count || fromJudgment.elliotList.Total() != count) {
            return false;
        }

        Elliot *anchor = fromOriginal.getElliot(current);
        Elliot *selected = fromJudgment.getElliot(current);
        if (anchor == NULL || selected == NULL || anchor != fromOriginal.elliotCurrent
                || selected != fromJudgment.elliotCurrent || anchor.isBuy != selected.isBuy) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            ENUM_TIMEFRAMES frame = ElliotTimeFrameRange::at(i);
            Elliot *original = fromOriginal.getElliot(frame);
            Elliot *judgment = fromJudgment.getElliot(frame);
            if (!validFrame(original, frame, fromOriginal.marketContext.symbolName)
                    || !validFrame(judgment, frame, fromOriginal.marketContext.symbolName)) {
                return false;
            }

            if (fromSnapshot && (original == judgment || original.currentOhlcBarTime <= 0
                    || original.currentOhlcBarTime != judgment.currentOhlcBarTime
                    || original.previousOhlcBarTime != judgment.previousOhlcBarTime)) {
                return false;
            }

            if (!matchesDirection(current, frame, frame == fromFirst || frame == second,
                    anchor.isBuy, original.isBuy, judgment.isBuy)) {
                return false;
            }
        }

        return true;
    }

private:
    /**
     * 足ごとの銘柄・時間足・方向表示と波動の存在を確認する。
     */
    static bool validFrame(Elliot *fromFrame, const ENUM_TIMEFRAMES fromExpected, const string fromSymbol) {
        return fromFrame != NULL && fromFrame.marketContext.timeFrame == fromExpected
            && fromFrame.marketContext.symbolName == fromSymbol
            && fromFrame.buySellLabel == Constant::getBuySell(fromFrame.isBuy)
            && fromFrame.getLatestWave() != NULL && fromFrame.getLatestPoint() != NULL;
    }

    /**
     * 指定足だけ反転を許す。M5のD1は補正可能だが、未補正時の同方向必須足には含めない。
     */
    static bool matchesDirection(const ENUM_TIMEFRAMES fromCurrent, const ENUM_TIMEFRAMES fromFrame,
            const bool fromTarget, const bool fromBuy, const bool fromOriginalBuy, const bool fromJudgmentBuy) {
        if (fromTarget) {
            return fromOriginalBuy != fromBuy && fromJudgmentBuy == fromBuy;
        }

        if (fromOriginalBuy != fromJudgmentBuy) {
            return false;
        }

        bool required = AlertCorrectionTimeFrame::isAllowed(fromCurrent, fromFrame)
            && !(fromCurrent == PERIOD_M5 && fromFrame == PERIOD_D1);
        if (fromCurrent == PERIOD_M1 && (fromFrame == PERIOD_M5 || fromFrame == PERIOD_M1)) {
            required = true;
        }

        return !required || fromOriginalBuy == fromBuy;
    }
};

#endif // MSTNG_ELLIOT_CORRECTION_OUTPUT_MQH
