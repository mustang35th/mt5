//+------------------------------------------------------------------+
//|                                     Mtf3In3AlertAllEvaluator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_ALL_EVALUATOR_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_ALL_EVALUATOR_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllWindow.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertReadiness.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertAllRun.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertPendingSnapshots.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 全通貨アラートの1通貨分の判定と保存待ちへの引き渡しを行う。
 */
class Mtf3In3AlertAllEvaluator {
public:
    /**
     * Controllerが所有する判定設定、H1評価期間、共通Runを参照する。
     */
    void bind(
        ZigZagElliotConfig &fromConfig,
        Mtf3In3AlertAllWindow &fromWindow,
        Mtf3In3AlertAllRun &fromRun
    ) {
        this.config = GetPointer(fromConfig);
        this.window = GetPointer(fromWindow);
        this.run = GetPointer(fromRun);
    }

    /**
     * 1通貨の判定前後で基準足を確認し、保存対象のみSnapshotを固定する。
     * 保存開始前やアラート不成立でも判定済み時刻を進める。
     *
     * @return 判定と必要なSnapshot生成が完了した場合true
     */
    bool evaluateSymbol(
        Mtf3In3AlertSymbolState *fromState,
        ElliotAllList *fromElliotAllList,
        const datetime fromH1BarTime,
        const datetime fromDecisionTime,
        const bool fromPersistenceAllowed,
        const string fromMethod
    ) {
        ElliotAll *elliotAll = NULL;

        if (fromState != NULL) {
            elliotAll = Mtf3In3AlertReadiness::findElliotAll(
                fromElliotAllList,
                fromState.symbolName
            );
        }

        if (!Mtf3In3AlertReadiness::isSymbolStateReady(
                this.window.lastCompletedH1BarTime,
                fromState,
                elliotAll,
                fromH1BarTime,
                fromDecisionTime
            )) {
            string symbolName = "NULL";

            if (fromState != NULL) {
                symbolName = fromState.symbolName;
            }

            this.run.setFatalError(
                fromMethod,
                "invalid symbol state before alert analysis symbol="
                    + symbolName
            );

            return false;
        }

        elliotAll.isH1DisplayWaveEntryLimitEnabled =
            this.config.h1DisplayWaveEntryLimitEnabled;
        elliotAll.isCurrencyStrengthEntryFilterEnabled = false;

        fromState.expertAdvisor.analyze(
            elliotAll,
            fromState.signalCount
        );

        if (TimeCurrent() != fromDecisionTime
                || elliotAll.tradeTimeInfo.serverTime
                    != fromDecisionTime
                || !Mtf3In3AlertReadiness::isSymbolAnchorReady(
                    fromState.symbolName,
                    fromH1BarTime,
                    fromDecisionTime
                )) {
            this.run.setFatalError(
                fromMethod,
                "H1 boundary changed during alert analysis symbol="
                    + fromState.symbolName
            );

            return false;
        }

        fromState.lastEvaluatedH1BarTime = fromH1BarTime;

        if (!fromState.expertAdvisor.isAlert
                || !fromPersistenceAllowed) {
            return true;
        }

        if (!Mtf3In3AlertPendingSnapshots::stageSnapshot(
                fromState, elliotAll, this.run, fromH1BarTime, fromDecisionTime
            )) {
            this.run.setFatalError(
                fromMethod,
                "failed to build synchronized H1 snapshot symbol="
                    + fromState.symbolName
            );

            return false;
        }

        return true;
    }

private:
    /** 全通貨で共有するH1判定設定 */
    ZigZagElliotConfig *config;

    /** 直前の評価完了足 */
    Mtf3In3AlertAllWindow *window;

    /** 保存先と致命的エラーを管理する共通Run */
    Mtf3In3AlertAllRun *run;
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_ALL_EVALUATOR_MQH
