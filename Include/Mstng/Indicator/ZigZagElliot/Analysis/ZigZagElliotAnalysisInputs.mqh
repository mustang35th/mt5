//+------------------------------------------------------------------+
//|                                   ZigZagElliotAnalysisInputs.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ANALYSIS_INPUTS_MQH
#define MSTNG_ZIGZAG_ELLIOT_ANALYSIS_INPUTS_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 通常版とMonitorで再利用する分析に、今回の判定条件と借用ハンドルを反映する。
 * 描画の再利用とメール送信の設定は呼出側が管理する。
 */
class ZigZagElliotAnalysisInputs {
public:
    /**
     * 新規作成時も再利用時も同じ分析条件を設定する。
     */
    static void configure(ElliotAll &fromAnalysis, const bool fromTimerMode,
            const ENUM_TIMEFRAMES fromStartFrame, OscillatorHandlePool *fromPool,
            const bool fromLimitH1, const bool fromFilterStrength) {
        fromAnalysis.isTimer = fromTimerMode;
        fromAnalysis.setAnalysisStartTimeFrame(fromStartFrame);
        fromAnalysis.isH1DisplayWaveEntryLimitEnabled = fromLimitH1;
        fromAnalysis.isCurrencyStrengthEntryFilterEnabled = fromFilterStrength;
        fromAnalysis.setOscillatorHandlePool(fromPool);
    }

    /**
     * 今回の取得済み順位と実行間隔を固定する。
     */
    static void applyExecutionInfo(ElliotAll &fromAnalysis, CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const int fromTimerSeconds) {
        fromAnalysis.setCurrencyStrengthExecutionInfo(fromExecutionInfo);
        fromAnalysis.timerSeconds = fromTimerSeconds;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_ANALYSIS_INPUTS_MQH
