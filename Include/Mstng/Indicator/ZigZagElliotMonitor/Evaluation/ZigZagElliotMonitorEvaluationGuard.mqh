//+------------------------------------------------------------------+
//|                           ZigZagElliotMonitorEvaluationGuard.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_EVALUATION_GUARD_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_EVALUATION_GUARD_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * 監視対象の気配・対象足と分析結果の整合性を、その都度取得して確認する。
 */
class ZigZagElliotMonitorEvaluationGuard {
public:
    /**
     * 対象足・順位用M5が現在枠のままで、30秒以内の有効な気配があるか確認する。
     */
    static bool getFreshQuote(ZigZagElliotMonitorSymbolState &fromState, MqlTick &fromQuote) {
        datetime serverTime = TimeTradeServer();
        if (serverTime <= 0) {
            serverTime = TimeCurrent();
        }

        if (fromState.evaluationState.getEvaluationBarTime() <= 0 || serverTime < fromState.evaluationState.getEvaluationBarTime()
                || serverTime >= fromState.evaluationState.getEvaluationBarTime() + PeriodSeconds(_Period)
                || M5BarTime::getBarTime(serverTime) != fromState.evaluationState.getTargetM5BarTime()
                || iTime(fromState.symbolName, _Period, 0) != fromState.evaluationState.getEvaluationBarTime()
                || (_Period == PERIOD_M1 && iTime(fromState.symbolName, PERIOD_M5, 0)
                    != fromState.evaluationState.getTargetM5BarTime())
                || !SymbolInfoTick(fromState.symbolName, fromQuote)) {
            return false;
        }

        return MathIsValidNumber(fromQuote.bid) && MathIsValidNumber(fromQuote.ask)
            && fromQuote.bid > 0.0 && fromQuote.ask >= fromQuote.bid
            && fromQuote.time >= fromState.evaluationState.getEvaluationBarTime()
            && fromQuote.time < fromState.evaluationState.getEvaluationBarTime() + PeriodSeconds(_Period)
            && fromQuote.time <= serverTime + 2 && serverTime - fromQuote.time <= 30;
    }

    /**
     * 全通貨確認後に気配の有効期限と監視足別のスプレッド上限を再確認する。
     * 再分析・シグナル回数加算は行わず、選定用スプレッドだけ更新する。
     */
    static bool prepareAutoDisplay(ZigZagElliotMonitorSymbolState &fromState, const datetime fromBarTime) {
        MqlTick quote;
        if (!fromState.result.isCurrentEntry(fromBarTime)
                || fromState.evaluationState.getEvaluationBarTime() != fromBarTime
                || !ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, quote)) {
            return false;
        }

        double pipSize = RateUtil::getPoint(fromState.marketContext)
            * RateUtil::getPipInPoints(fromState.marketContext);
        if (!MathIsValidNumber(pipSize) || pipSize <= 0.0) {
            return false;
        }

        // 3pips超を丸めて通さないよう、表示用のpips丸めは行わない。
        double spread = (quote.ask - quote.bid) / pipSize;
        if (!MathIsValidNumber(spread) || spread < 0.0 || spread > MonitorFrame::spreadLimit() + 0.000000001) {
            return false;
        }

        fromState.result.priority.spreadPips = spread;

        return true;
    }

    /**
     * 対象足・順位用M5枠、最新気配の鮮度と元分析の参照・時刻を確認する。
     * 同じ足の通常のティック変動は許容し、採用した開始時気配で判定する。
     * 補正再分析の内部にある元OHLC照合は、既存クラスの規則を維持する。
     */
    static bool isEvaluationStable(ZigZagElliotMonitorSymbolState &fromState,
            ElliotAll *fromOriginal) {
        MqlTick currentQuote;
        if (fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded
                || fromOriginal.marketContext.symbolName != fromState.symbolName
                || fromOriginal.marketContext.timeFrame != _Period
                || fromOriginal.elliotCurrent == NULL
                || fromOriginal.elliotCurrent != fromOriginal.getElliot(_Period)
                || !ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, currentQuote)) {
            return false;
        }

        int frameCount = ElliotTimeFrameRange::countThrough(_Period);
        for (int i = 0; i < frameCount; i++) {
            ENUM_TIMEFRAMES timeFrame = ElliotTimeFrameRange::at(i);
            Elliot *elliot = fromOriginal.getElliot(timeFrame);
            if (elliot == NULL || elliot.getLatestPoint() == NULL || elliot.getLatestWave() == NULL
                    || elliot.marketContext.symbolName != fromState.symbolName
                    || elliot.marketContext.timeFrame != timeFrame
                    || elliot.currentOhlcBarTime <= 0 || elliot.previousOhlcBarTime <= 0
                    || elliot.previousOhlcBarTime >= elliot.currentOhlcBarTime) {
                return false;
            }

            if ((timeFrame == _Period && elliot.currentOhlcBarTime != fromState.evaluationState.getEvaluationBarTime())
                    || (timeFrame == PERIOD_M5 && elliot.currentOhlcBarTime != fromState.evaluationState.getTargetM5BarTime())) {
                return false;
            }
        }

        return ZigZagElliotMonitorEvaluationGuard::getFreshQuote(fromState, currentQuote);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_EVALUATION_GUARD_MQH
