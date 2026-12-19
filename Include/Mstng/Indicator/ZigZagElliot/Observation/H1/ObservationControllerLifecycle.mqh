//+------------------------------------------------------------------+
//|                               ObservationControllerLifecycle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_CONTROLLER_LIFECYCLE_MQH
#define MSTNG_ZZE_OBSERVATION_CONTROLLER_LIFECYCLE_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotTargetSymbolResolver.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationHistoryPreparation.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>

/**
 * H1・M5収集のタイマーと動的に生成する通貨一覧・分析ハンドルを管理する。
 */
class ObservationControllerLifecycle {
public:
    /**
     * 通貨一覧とハンドルの所有状態を初期化する。
     */
    ObservationControllerLifecycle() {
        this.symbolNameInfoAll = NULL;
        this.oscillatorHandleManager = NULL;
        this.timerEnabled = false;
    }

    /**
     * 通貨を解決し、履歴準備を開始してから共有分析ハンドルを生成する。
     * 途中失敗時も呼出元のdestroyで他の収集リソースと順番に解放する。
     */
    bool prepareResources(
        ZigZagElliotObservationProfile &fromProfile,
        ObservationSymbolState &fromSymbols,
        ObservationHistoryPreparation &fromHistory,
        const datetime fromSaveStartTime,
        Logger &fromLogger,
        H1ElliotObservationAllStatus &fromStatus
    ) {
        this.symbolNameInfoAll = new SymbolNameInfoAll();

        if (this.symbolNameInfoAll == NULL) {
            fromStatus.message = "通貨一覧を生成できません";

            return false;
        }

        this.symbolNameInfoAll.setAll();

        if (!ElliotTargetSymbolResolver::resolveTargetSymbols(this.symbolNameInfoAll, fromLogger)) {
            fromStatus.message = "28通貨を解決できません";

            return false;
        }

        fromSymbols.initializeStateArrays(this.symbolNameInfoAll, fromProfile.isM5());
        fromHistory.warmUpTargetSymbols(
            fromSymbols, fromProfile, fromSaveStartTime
        );
        this.oscillatorHandleManager =
            new OscillatorHandleManager(
                fromProfile.getAnchorTimeFrame()
            );

        if (this.oscillatorHandleManager == NULL
                || !this.oscillatorHandleManager.setSymbolNameInfoAll(
                    this.symbolNameInfoAll
                )) {
            fromStatus.message = "分析ハンドルを生成できません";

            return false;
        }

        this.oscillatorHandleManager.setTimeframesFromMn1ToAll();

        return true;
    }

    /**
     * Snapshot生成処理で参照する共有ハンドル管理を返す。
     */
    OscillatorHandleManager *getHandleManager() {
        return this.oscillatorHandleManager;
    }

    /**
     * LIVEの巡回タイマーを開始する。
     */
    bool startTimer(const int fromSeconds) {
        this.timerEnabled = EventSetTimer(fromSeconds);

        return this.timerEnabled;
    }

    /**
     * このインスタンスが開始したタイマーを停止する。
     */
    void stopTimer() {
        if (this.timerEnabled) {
            EventKillTimer();
            this.timerEnabled = false;
        }
    }

    /**
     * 分析領域の破棄後にハンドル、通貨一覧の順で解放する。
     */
    void releaseResources() {
        if (this.oscillatorHandleManager != NULL) {
            delete this.oscillatorHandleManager;
            this.oscillatorHandleManager = NULL;
        }

        if (this.symbolNameInfoAll != NULL) {
            delete this.symbolNameInfoAll;
            this.symbolNameInfoAll = NULL;
        }
    }

private:
    /** 全対象シンボル一覧。 */
    SymbolNameInfoAll *symbolNameInfoAll;

    /** 全対象シンボルの共有オシレーターハンドル管理。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /** タイマー開始済みの場合true。 */
    bool timerEnabled;
};

#endif // MSTNG_ZZE_OBSERVATION_CONTROLLER_LIFECYCLE_MQH
