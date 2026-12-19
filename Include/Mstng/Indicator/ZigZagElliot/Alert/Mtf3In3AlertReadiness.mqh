//+------------------------------------------------------------------+
//|                                        Mtf3In3AlertReadiness.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_READINESS_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_READINESS_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>

/**
 * 全通貨の基準足・気配・波動分析結果と直前の評価状態を検証する。
 */
class Mtf3In3AlertReadiness {
public:
    /**
     * Checks one symbol for the anchored H1 and a current-H1 tick.
     *
     * @param fromSymbolName Broker symbol name.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when the symbol has reached the common H1 without a future tick.
     */
    static bool isSymbolAnchorReady(
        const string fromSymbolName,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromSymbolName == ""
                || iTime(fromSymbolName, PERIOD_H1, 0)
                    != fromH1BarTime) {
            return false;
        }

        MqlTick tick;
        ZeroMemory(tick);

        if (!SymbolInfoTick(fromSymbolName, tick)) {
            return false;
        }

        return tick.time >= fromH1BarTime
            && tick.time <= fromDecisionTime;
    }

    /**
     * Checks that the List batch has one successful result per state.
     *
     * @param fromElliotAllList List analysis batch.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when all 28 results are usable at the common H1.
     */
    static bool isBatchReady(
        CArrayObj &fromStates,
        ElliotAllList *fromElliotAllList,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromElliotAllList == NULL
                || fromElliotAllList.targetCount
                    != Mtf3In3AlertAllSettings::requiredTargetSymbolCount
                || fromElliotAllList.elliotAllList.Total()
                    != Mtf3In3AlertAllSettings::requiredTargetSymbolCount) {
            return false;
        }

        for (int i = 0; i < fromStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = fromStates.At(i);

            if (state == NULL) {
                return false;
            }

            ElliotAll *elliotAll = findElliotAll(
                fromElliotAllList,
                state.symbolName
            );

            if (elliotAll == NULL
                    || !elliotAll.isAnalysisSucceeded
                    || elliotAll.marketContext.timeFrame != PERIOD_H1
                    || !areAlertElliotsReady(elliotAll)
                    || elliotAll.tradeTimeInfo.serverTime
                        != fromDecisionTime
                    || !isSymbolAnchorReady(
                        state.symbolName,
                        fromH1BarTime,
                        fromDecisionTime
                    )) {
                return false;
            }
        }

        return true;
    }

    /**
     * Checks per-symbol continuity immediately before EA evaluation.
     *
     * @param fromState Per-symbol state.
     * @param fromElliotAll Reused List analysis.
     * @param fromH1BarTime Expected H1 open.
     * @param fromDecisionTime Actual common decision time.
     * @return True when the state can be advanced once.
     */
    static bool isSymbolStateReady(
        const datetime fromLastCompleted,
        Mtf3In3AlertSymbolState *fromState,
        ElliotAll *fromElliotAll,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime
    ) {
        if (fromState == NULL
                || fromState.expertAdvisor == NULL
                || fromState.signalCount == NULL
                || fromElliotAll == NULL
                || fromState.hasPendingSnapshot
                || fromState.lastEvaluatedH1BarTime
                    == fromH1BarTime
                || fromState.lastEvaluatedH1BarTime
                    > fromH1BarTime) {
            return false;
        }

        if (fromLastCompleted == 0) {
            if (fromState.lastEvaluatedH1BarTime != 0) {
                return false;
            }
        } else if (fromState.lastEvaluatedH1BarTime
                != fromLastCompleted) {
            return false;
        }

        return fromElliotAll.tradeTimeInfo.serverTime
                == fromDecisionTime
            && isSymbolAnchorReady(
                fromState.symbolName,
                fromH1BarTime,
                fromDecisionTime
            );
    }

    /**
     * Finds one symbol result in the reused List batch.
     *
     * @param fromElliotAllList List analysis batch.
     * @param fromSymbolName Broker symbol name.
     * @return Matching result, or NULL.
     */
    static ElliotAll *findElliotAll(
        ElliotAllList *fromElliotAllList,
        const string fromSymbolName
    ) {
        if (fromElliotAllList == NULL) {
            return NULL;
        }

        int total = fromElliotAllList.elliotAllList.Total();

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll =
                fromElliotAllList.elliotAllList.At(i);

            if (elliotAll != NULL
                    && elliotAll.marketContext.symbolName
                        == fromSymbolName) {
                return elliotAll;
            }
        }

        return NULL;
    }

private:
    /**
     * Checks Elliott objects dereferenced by the H1 MTF_3in3 engine.
     *
     * @param fromElliotAll Reused List analysis.
     * @return True when MN1 through H1 and two current points are available.
     */
    static bool areAlertElliotsReady(ElliotAll *fromElliotAll) {
        if (fromElliotAll == NULL
                || fromElliotAll.elliotCurrent == NULL
                || fromElliotAll.elliotCurrent.getLatestPoint2()
                    == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1,
            PERIOD_W1,
            PERIOD_D1,
            PERIOD_H4,
            PERIOD_H1
        };

        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);

            if (elliot == NULL
                    || elliot.getLatestWave() == NULL
                    || elliot.getLatestPoint() == NULL) {
                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_READINESS_MQH
