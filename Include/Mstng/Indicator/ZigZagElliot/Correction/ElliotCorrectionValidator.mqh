//+------------------------------------------------------------------+
//|                                    ElliotCorrectionValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CORRECTION_VALIDATOR_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CORRECTION_VALIDATOR_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ZigZagElliotAnalysisCheck.mqh>

/**
 * 補正比較の対象足を照合する。判定時の組み合わせだけ分析時刻の一致も要求する。
 */
class ElliotCorrectionValidator {
public:
    /**
     * 分析が完了し、現在足を参照できるか判定する。
     */
    static bool isReady(ElliotAll *fromAnalysis) {
        return ZigZagElliotAnalysisCheck::hasCurrent(fromAnalysis);
    }

    /**
     * 判定時の比較情報と同じ銘柄・時間足・対象足か確認する。足内の再分析は許容する。
     */
    static bool matchesBar(ElliotAll *fromAnalysis, const ElliotPanelComparisonData &fromData) {
        return isReady(fromAnalysis) && fromData.barTime > 0
            && fromData.symbolName == fromAnalysis.marketContext.symbolName
            && fromData.timeFrame == fromAnalysis.marketContext.timeFrame
            && fromData.barTime == fromAnalysis.elliotCurrent.currentOhlcBarTime;
    }

    /**
     * 元分析から設定した対象足に対し、同じ分析時刻の補正結果だけを許可する。
     */
    static bool matchesEvaluation(ElliotAll *fromOriginal, ElliotAll *fromCorrected,
            const ElliotPanelComparisonData &fromData) {
        return fromOriginal != NULL && matchesBar(fromCorrected, fromData)
            && fromOriginal.tradeTimeInfo.serverTime > 0
            && fromCorrected.tradeTimeInfo.serverTime == fromOriginal.tradeTimeInfo.serverTime;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_ELLIOT_CORRECTION_VALIDATOR_MQH
