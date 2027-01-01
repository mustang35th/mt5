//+------------------------------------------------------------------+
//|                               CurrencyStrengthElliotSnapshot.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_SNAPSHOT_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_SNAPSHOT_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotDatabase.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotPanels.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotTiming.mqh>

/**
 * 確定票の準備、集計と候補パネルへの反映。
 */
class CurrencyStrengthElliotSnapshot {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState,
            CurrencyStrengthElliotDatabase &fromDatabase,
            CurrencyStrengthElliotPanels &fromPanels,
            CurrencyStrengthElliotTiming &fromTiming) {
        this.state = GetPointer(fromState);
        this.database = GetPointer(fromDatabase);
        this.panels = GetPointer(fromPanels);
        this.timing = GetPointer(fromTiming);
    }

    /**
     * 全28通貨ペアを集計してランキングを更新する。
     *
     * @param fromM5BarTime 保存対象のM5足開始時刻。0の場合は現在足を使用する。
     * @return 成功、未準備、または処理失敗。
     */
    CurrencyStrengthExecutionStatus execute(const datetime fromM5BarTime) {
        if (state.calculator == NULL
                || state.oscillatorHandleManager == NULL
                || state.drawList == NULL) {
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.suspendAndTracking();
            }

            return currencyStrengthExecutionFailed;
        }

        bool isTester = Util::isStrategyTester();
        datetime m5BarTime = fromM5BarTime;

        if (m5BarTime <= 0) {
            m5BarTime = iTime(_Symbol, PERIOD_M5, 0);
        }

        ulong calculationStartMicroseconds = 0;
        if (!isTester) {
            calculationStartMicroseconds = GetMicrosecondCount();
        }

        bool isDrawingEnabled = !isTester || MQLInfoInteger(MQL_VISUAL_MODE);
        int readyH1PairCount = 0;
        if (!state.calculator.prepareClosedH1Votes(_Symbol, m5BarTime, readyH1PairCount)) {
            if (isDrawingEnabled && state.drawSnapshotHeader != NULL
                    && (state.pendingH1M5BarTime != m5BarTime || state.readyH1PairCount != readyH1PairCount)) {
                if (!state.drawSnapshotHeader.draw(state.displayedCompleteM5BarTime,
                        readyH1PairCount, state.calculator.getExpectedPairCount(), true)) {
                    state.logger.error(__FUNCTION__, "currency strength H1 waiting header draw failed");
                }
            }

            state.readyH1PairCount = readyH1PairCount;
            state.pendingH1M5BarTime = m5BarTime;

            return currencyStrengthExecutionNotReady;
        }

        state.pendingH1M5BarTime = 0;
        state.readyH1PairCount = -1;
        state.entryEmaRetryTick = 0;
        bool isCalculated = state.calculator.calculateAt(
            state.oscillatorHandleManager,
            _Symbol,
            m5BarTime
        );
        state.scoreSnapshotReady = isCalculated;
        if (!isTester) {
            timing.recordCalculation(calculationStartMicroseconds);
        }

        DrawChartRedrawBatch redrawBatch;
        bool isComplete = state.calculator.validPairCount
            == state.calculator.getExpectedPairCount();
        state.displayedCompleteM5BarTime = 0;
        if (isCalculated && isComplete) {
            state.displayedCompleteM5BarTime = m5BarTime;
        }

        if (isDrawingEnabled && state.drawSnapshotHeader != NULL) {
            panels.updateSnapshotHeaderWidth();
            if (!state.drawSnapshotHeader.draw(
                m5BarTime,
                state.calculator.validPairCount,
                state.calculator.getExpectedPairCount()
            )) {
                state.logger.error(__FUNCTION__, "currency strength snapshot header draw failed");
                state.drawSnapshotHeader.clear();
            }
        }

        bool isRankComparisonDrawn = false;
        if (isDrawingEnabled && state.drawRankComparison != NULL) {
            isRankComparisonDrawn = state.drawRankComparison.draw(
                state.calculator,
                m5BarTime
            );
            if (!isRankComparisonDrawn) {
                state.logger.error(__FUNCTION__, "currency strength rank comparison draw failed");
                state.drawRankComparison.clear();
            }
        }

        if (isDrawingEnabled && state.drawRegionRankComparison != NULL) {
            if (!state.drawRegionRankComparison.draw(state.drawRankComparison)) {
                state.logger.error(__FUNCTION__, "currency strength region rank comparison draw failed");
                state.drawRegionRankComparison.clear();
                panels.clearRegionSelection();
            }

            DrawChartRedrawBatch::request(0);
        }

        if (!isCalculated) {
            if (isDrawingEnabled) {
                panels.drawScorePanel();
                if (state.drawEntryCandidateList != NULL) {
                    state.drawEntryCandidateList.suspendAndTracking();
                }

                panels.synchronizePairSelection(false);
            }

            if (!isTester) {
                state.logger.error(__FUNCTION__, "currency strength calculation failed");

                return currencyStrengthExecutionFailed;
            }

            if (state.calculator.hasLastCalculationFatalError()) {
                return currencyStrengthExecutionFailed;
            }

            return currencyStrengthExecutionNotReady;
        }

        if (isDrawingEnabled) {
            panels.drawScorePanel();

            bool areCandidatesReady = false;
            if (state.config.showEntryCandidates
                    && state.entryCandidateList != NULL
                    && state.drawEntryCandidateList != NULL) {
                if (!state.entryCandidateList.build(state.calculator)) {
                    state.logger.error(
                        __FUNCTION__,
                        "currency strength entry candidate build failed"
                    );
                    state.drawEntryCandidateList.suspendAndTracking();
                    state.drawEntryCandidateList.clear();
                } else {
                    state.entryCandidateM5BarTime = m5BarTime;
                    if (!state.entryCandidateList.updateH1Ema(
                        state.calculator,
                        state.h1EmaProvider,
                        m5BarTime
                    )) {
                        state.logger.debug(__FUNCTION__, "currency strength H4/H1 EMA200 is not ready");
                        if (!isTester) {
                            state.entryEmaRetryTick = GetTickCount64() + (ulong)liveH1RetrySeconds * 1000;
                        }
                    }

                    panels.refreshEntryContinuation();
                    if (!state.drawEntryCandidateList.draw(
                        state.entryCandidateList
                    )) {
                        state.logger.error(
                            __FUNCTION__,
                            "currency strength entry candidate draw failed"
                        );
                    } else {
                        areCandidatesReady = state.entryCandidateList.isRankingReady();
                    }
                }
            }

            panels.synchronizePairSelection(areCandidatesReady && isRankComparisonDrawn);
        }

        redrawBatch.finish();

        return database.saveSnapshot(m5BarTime, isTester, isComplete);
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 集計結果の保存条件、年別DBと保持期限の管理。 */
    CurrencyStrengthElliotDatabase *database;

    /** 各パネルの配置、描画と選択の同期。 */
    CurrencyStrengthElliotPanels *panels;

    /** 通常チャートの処理時間の記録と表示。 */
    CurrencyStrengthElliotTiming *timing;
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_SNAPSHOT_MQH
