//+------------------------------------------------------------------+
//|                                    ZigZagElliotAnalysisCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ANALYSIS_CHECK_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ANALYSIS_CHECK_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 分析結果の参照条件。気配の鮮度と足交代の検査は呼出元で行う。
 */
class ZigZagElliotAnalysisCheck {
public:
    /**
     * 現在足を参照できる分析か確認する。
     */
    static bool hasCurrent(ElliotAll *fromAnalysis) {
        return fromAnalysis != NULL && fromAnalysis.isAnalysisSucceeded && fromAnalysis.elliotCurrent != NULL;
    }

    /**
     * 指定した銘柄・時間足の分析が完了したか確認する。
     */
    static bool matches(ElliotAll *fromAnalysis, const string fromSymbol, const ENUM_TIMEFRAMES fromFrame) {
        return fromAnalysis != NULL && fromAnalysis.isAnalysisSucceeded
            && fromAnalysis.marketContext.symbolName == fromSymbol && fromAnalysis.marketContext.timeFrame == fromFrame;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_ANALYSIS_CHECK_MQH
