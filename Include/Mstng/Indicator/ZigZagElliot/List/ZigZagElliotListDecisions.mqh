//+------------------------------------------------------------------+
//|                                    ZigZagElliotListDecisions.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_DECISIONS_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_DECISIONS_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * List表示足と独立H1の方向一致判定を生成・管理する。
 */
class ZigZagElliotListDecisions {
public:
    /**
     * 判定を未生成の状態にする。
     */
    ZigZagElliotListDecisions() {
        this.alignmentDecision = NULL;
        this.h1AlignmentDecision = NULL;
    }

    /**
     * 表示足と独立H1に対応する判定条件を作成し、対象時間足を検証する。
     */
    int initializeDecisions(
        MarketContext &fromMarketContext,
        Logger &fromLogger,
        const bool fromIndependentMode,
        const ENUM_TIMEFRAMES fromAlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromAlignmentRule,
        const bool fromD1Ema200Required,
        const ENUM_TIMEFRAMES fromH1AlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromH1AlignmentRule,
        const ENUM_TIMEFRAMES fromH1D1AlignmentStartTimeFrame,
        const ElliotDirectionAlignmentRule fromH1D1AlignmentRule
    ) {
        this.alignmentDecision = new ElliotDirectionAlignmentDecision(
            fromAlignmentStartTimeFrame,
            fromAlignmentRule,
            fromD1Ema200Required
        );

        if (this.alignmentDecision == NULL) {
            fromLogger.error(__FUNCTION__, "failed to create alignment decision");

            return INIT_FAILED;
        }

        if (fromMarketContext.timeFrame == PERIOD_H1) {
            this.alignmentDecision.setH1D1Condition(
                fromH1D1AlignmentStartTimeFrame,
                fromH1D1AlignmentRule
            );
        }

        ENUM_TIMEFRAMES alignmentTimeFrames[];

        if (!this.alignmentDecision.buildTargetTimeFrames(
            fromMarketContext.timeFrame,
            alignmentTimeFrames
        )) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "failed to build alignment timeframe range start=%s current=%s",
                    TimeUtil::convertTimeFrameToString(
                        fromAlignmentStartTimeFrame
                    ),
                    fromMarketContext.timeFrameLabel
                )
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (fromIndependentMode) {
            if (fromMarketContext.timeFrame != PERIOD_M5) {
                fromLogger.error(
                    __FUNCTION__,
                    "H1/M5 independent mode requires M5 market context"
                );

                return INIT_PARAMETERS_INCORRECT;
            }

            this.h1AlignmentDecision =
                new ElliotDirectionAlignmentDecision(
                    fromH1AlignmentStartTimeFrame,
                    fromH1AlignmentRule
                );

            if (this.h1AlignmentDecision == NULL) {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to create H1 alignment decision"
                );

                return INIT_FAILED;
            }

            this.h1AlignmentDecision.setH1D1Condition(
                fromH1D1AlignmentStartTimeFrame,
                fromH1D1AlignmentRule
            );

            ENUM_TIMEFRAMES h1AlignmentTimeFrames[];

            if (!this.h1AlignmentDecision.buildTargetTimeFrames(
                PERIOD_H1,
                h1AlignmentTimeFrames
            )) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "failed to build H1 alignment timeframe range start=%s",
                        TimeUtil::convertTimeFrameToString(
                            fromH1AlignmentStartTimeFrame
                        )
                    )
                );

                return INIT_PARAMETERS_INCORRECT;
            }
        }

        return INIT_SUCCEEDED;
    }

    /**
     * 一覧と再試行で共有する表示足の判定を返す。
     */
    ElliotDirectionAlignmentDecision *getPrimary() {
        return this.alignmentDecision;
    }

    /**
     * 独立2段表示用のH1判定を返す。通常表示ではNULLを返す。
     */
    ElliotDirectionAlignmentDecision *getIndependentH1() {
        return this.h1AlignmentDecision;
    }

    /**
     * 途中まで生成した場合も両方の判定を解放する。
     */
    void destroy() {
        if (this.alignmentDecision != NULL) {
            delete this.alignmentDecision;
            this.alignmentDecision = NULL;
        }

        if (this.h1AlignmentDecision != NULL) {
            delete this.h1AlignmentDecision;
            this.h1AlignmentDecision = NULL;
        }
    }

private:
    /** 指定開始足から表示足までの方向一致判定。 */
    ElliotDirectionAlignmentDecision *alignmentDecision;

    /** 独立2段表示で使用するH1方向一致判定。 */
    ElliotDirectionAlignmentDecision *h1AlignmentDecision;
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_DECISIONS_MQH
