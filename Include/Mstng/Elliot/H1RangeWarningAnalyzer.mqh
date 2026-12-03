//+------------------------------------------------------------------+
//|                                       H1RangeWarningAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_ANALYZER_MQH
#define MSTNG_H1_RANGE_WARNING_ANALYZER_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 指定した採用分析のH1波動から値幅注意を構成する。再分析・レート取得は行わない。
 */
class H1RangeWarningAnalyzer {
public:
    /**
     * 表の値幅と同じ最新ポイント間pipsを使用する。方向はWaveの上昇・下降を使う。
     */
    static void build(ElliotAll *fromAnalysis, const bool fromEnabled, const double fromThreshold,
            const bool fromIsBuy, const JpyPipConversion &fromConversion, H1RangeWarning &fromResult) {
        fromResult.clear();
        fromResult.enabled = fromEnabled;
        fromResult.threshold = fromThreshold;
        fromResult.entryDirection = -1;
        if (fromIsBuy) {
            fromResult.entryDirection = 1;
        }

        fromResult.conversion = fromConversion;
        if (fromAnalysis != NULL && fromAnalysis.isAnalysisSucceeded && fromAnalysis.elliotCurrent != NULL) {
            Elliot *elliot = fromAnalysis.getElliot(PERIOD_H1);
            if (elliot != NULL && elliot.marketContext.timeFrame == PERIOD_H1
                    && elliot.marketContext.symbolName == fromAnalysis.marketContext.symbolName) {
                Wave *wave = elliot.getLatestWave();
                if (wave != NULL && wave.zigZagPointList.Total() >= 2) {
                    ZigZagPoint *point = wave.getLatestPoint();
                    if (point != NULL && MathIsValidNumber(point.pipsDiff) && point.pipsDiff != EMPTY_VALUE) {
                        fromResult.waveDirection = -1;
                        if (wave.isUptrend) {
                            fromResult.waveDirection = 1;
                        }

                        fromResult.hasPips = true;
                        fromResult.pips = MathAbs(point.pipsDiff);
                    }
                }
            }
        }

        fromResult.evaluate();
    }
};

#endif
