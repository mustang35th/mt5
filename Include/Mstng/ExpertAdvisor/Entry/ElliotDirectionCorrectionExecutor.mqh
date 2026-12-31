//+------------------------------------------------------------------+
//|                            ElliotDirectionCorrectionExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_DIRECTION_CORRECTION_EXECUTOR_MQH
#define MSTNG_ELLIOT_DIRECTION_CORRECTION_EXECUTOR_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotCorrectionResources.mqh>

/**
 * M15・H1の単一足補正に共通する入力確認と再分析を行う。
 * 補正の要否と対象足の決定は各Strategyが行う。
 */
class ElliotDirectionCorrectionExecutor {
public:
    /**
     * 元の分析が同じ銘柄・対象足で正常に完了しているか確認する。
     */
    static bool isSourceValid(ElliotAll *fromOriginal, MarketContext &fromMarketContext,
            const ENUM_TIMEFRAMES fromExpected) {
        return fromMarketContext.timeFrame == fromExpected
            && fromOriginal != NULL && fromOriginal.isAnalysisSucceeded
            && fromOriginal.marketContext.timeFrame == fromExpected
            && fromOriginal.marketContext.symbolName == fromMarketContext.symbolName;
    }

    /**
     * 作業領域を再利用し、成功した場合だけ補正時間足を確定する。
     */
    static bool execute(ElliotAll *fromOriginal, MarketContext &fromMarketContext,
            const ENUM_TIMEFRAMES fromTarget, const bool fromIsBuy,
            ElliotAll *&fromCorrected, ENUM_TIMEFRAMES &fromTimeFrame) {
        if (fromCorrected == NULL) {
            fromCorrected = new ElliotAll(fromMarketContext);
        }

        if (fromCorrected == NULL
                || !fromCorrected.analyzeWithDirectionCorrection(fromOriginal, fromTarget, fromIsBuy)) {
            ElliotCorrectionResources::reset(fromCorrected, fromTimeFrame);
            return false;
        }

        fromTimeFrame = fromTarget;

        return true;
    }
};

#endif // MSTNG_ELLIOT_DIRECTION_CORRECTION_EXECUTOR_MQH
