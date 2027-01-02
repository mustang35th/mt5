//+------------------------------------------------------------------+
//|                                   CurrencyStrengthElliotLive.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_LIVE_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_LIVE_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotHistory.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotPanels.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotSnapshot.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotTiming.mqh>

/**
 * 通常チャートの更新、タイマーと再試行。
 */
class CurrencyStrengthElliotLive {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState,
            CurrencyStrengthElliotHistory &fromHistory,
            CurrencyStrengthElliotPanels &fromPanels,
            CurrencyStrengthElliotSnapshot &fromSnapshot,
            CurrencyStrengthElliotTiming &fromTiming) {
        this.state = GetPointer(fromState);
        this.history = GetPointer(fromHistory);
        this.panels = GetPointer(fromPanels);
        this.snapshot = GetPointer(fromSnapshot);
        this.timing = GetPointer(fromTiming);
    }

    /**
     * タイマーごとに通貨強弱を更新する。
     */
    void onTimer() {
        history.expireRankHistoryNavigation();
        if (Util::isStrategyTester()) {
            return;
        }

        ulong timerTick = GetTickCount64();
        if (timerTick < state.nextRegularTimerTick) {
            if (state.pendingH1M5BarTime > 0) {
                processLiveSnapshot(false, "H1_RETRY");
            } else if (state.liveSaveRetryTick > 0 && timerTick >= state.liveSaveRetryTick) {
                processLiveSnapshot(true, "SAVE_RETRY");
            }

            retryEntryEma();
            updateLiveTimer();

            return;
        }

        state.nextRegularTimerTick = timerTick + (ulong)state.config.refreshSeconds * 1000;
        ulong timerStartMicroseconds = GetMicrosecondCount();
        ulong timingRevision = timing.revision();
        panels.cleanupOrphanedScorePanels();
        processLiveSnapshot(true, "TIMER");
        updateLiveTimer();
        panels.drawDailyRangePanel(true);
        if (state.drawEntryCandidateList != NULL) {
            state.drawEntryCandidateList.refreshNewMarkers();
        }

        timing.finishTimer(timerStartMicroseconds, timingRevision);
    }

    /**
     * LIVEの現在M5足を集計する。
     *
     * 新規M5足は最初のティックで実行する。
     * タイマーからの呼び出しでは、同じM5足でも定期更新と失敗再試行を行う。
     *
     * @param fromForceRefresh 同じM5足でも定期更新する場合true。
     * @param fromTrigger 診断用の呼出元。INIT・TIMER・TICK・H1_RETRY・SAVE_RETRY。
     */
    void processLiveSnapshot(const bool fromForceRefresh, const string fromTrigger = "TICK") {
        if (Util::isStrategyTester()) {
            return;
        }

        datetime currentM5BarTime = iTime(_Symbol, PERIOD_M5, 0);

        if (currentM5BarTime <= 0) {
            return;
        }

        ulong nowTick = GetTickCount64();
        if (currentM5BarTime == state.lastLiveAttemptM5BarTime) {
            if (state.pendingH1M5BarTime == currentM5BarTime) {
                if (nowTick - state.lastLiveAttemptTick < (ulong)liveH1RetrySeconds * 1000) {
                    return;
                }
            } else if (!fromForceRefresh
                    || nowTick - state.lastLiveAttemptTick < (ulong)MathMin(state.config.refreshSeconds, liveH1RetrySeconds) * 1000) {
                return;
            }
        }

        bool hadRetry = state.pendingH1M5BarTime > 0 || state.liveSaveRetryTick > 0;
        if (currentM5BarTime != state.lastLiveAttemptM5BarTime) {
            checkLiveBarChange(currentM5BarTime);
            state.liveBarSaved = false;
            state.liveSaveRetryCount = 0;
        }

        string previousSaveStatus = state.liveSaveStatus;
        state.liveSaveRetryTick = 0;
        state.lastLiveAttemptM5BarTime = currentM5BarTime;
        state.lastLiveAttemptTick = nowTick;
        timing.beginExecution();
        ulong executionStartMicroseconds = GetMicrosecondCount();
        CurrencyStrengthExecutionStatus result = snapshot.execute(currentM5BarTime);
        timing.recordStatus(result);
        if (state.pendingH1M5BarTime > 0) {
            state.liveSaveStatus = "WAIT_H1";
        } else if (state.config.databaseEnabled && result != currencyStrengthExecutionSucceeded) {
            if (state.liveSaveStatus == "NOT_ATTEMPTED") {
                state.liveSaveStatus = "CALC_FAILED";
            }

            if (!state.liveBarSaved || state.config.databaseSaveEveryRefresh) {
                scheduleSaveRetry();
            }
        } else if (state.liveSaveStatus == "SAVED" || state.liveSaveStatus == "ALREADY_SAVED") {
            state.liveBarSaved = true;
        }

        if (state.config.databaseEnabled && state.liveSaveStatus != previousSaveStatus
                && (state.liveSaveRetryCount > 0 || result == currencyStrengthExecutionFailed)) {
            state.logger.info(__FUNCTION__, "CSE_SAVE bar=" + TimeToString(currentM5BarTime, TIME_DATE | TIME_SECONDS)
                + " save=" + state.liveSaveStatus + " retry=" + IntegerToString(state.liveSaveRetryCount));
        }

        if (state.pendingH1M5BarTime > 0 || hadRetry || state.entryEmaRetryTick > 0 || state.liveSaveRetryTick > 0) {
            updateLiveTimer();
        }

        if (state.pendingH1M5BarTime > 0) {
            return;
        }

        timing.finishExecution(executionStartMicroseconds, fromTrigger);
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 履歴の選択と前後移動。 */
    CurrencyStrengthElliotHistory *history;

    /** 各パネルの配置、描画と選択の同期。 */
    CurrencyStrengthElliotPanels *panels;

    /** 確定票の準備、集計と候補パネルへの反映。 */
    CurrencyStrengthElliotSnapshot *snapshot;

    /** 通常チャートの処理時間の記録と表示。 */
    CurrencyStrengthElliotTiming *timing;

    /**
     * 前回の未保存と、休場を含むチャート足の時間差を区別する。存在しない足には書き込まない。
     */
    void checkLiveBarChange(const datetime fromBar) {
        datetime previous = state.lastLiveAttemptM5BarTime;
        if (!state.config.databaseEnabled || previous <= 0 || fromBar <= previous) {
            return;
        }

        if (!state.liveBarSaved) {
            state.logger.info(__FUNCTION__, "CSE_SAVE_PENDING bar=" + TimeToString(previous, TIME_DATE | TIME_SECONDS)
                + " last=" + state.liveSaveStatus + " retry=" + IntegerToString(state.liveSaveRetryCount)
                + " readyH1=" + IntegerToString(state.readyH1PairCount)
                + " validPairs=" + IntegerToString(state.calculator.validPairCount));
        }

        int seconds = PeriodSeconds(PERIOD_M5);
        if (seconds > 0 && fromBar - previous > seconds) {
            state.logger.info(__FUNCTION__, "CSE_BAR_GAP symbol=" + _Symbol
                + " previous=" + TimeToString(previous, TIME_DATE | TIME_SECONDS)
                + " current=" + TimeToString(fromBar, TIME_DATE | TIME_SECONDS)
                + " intervals=" + IntegerToString((fromBar - previous) / seconds - 1));
        }
    }

    /**
     * 通常更新より早く再確認できる場合だけ、同じ足で最大3回追加集計する。
     */
    void scheduleSaveRetry() {
        if (state.liveSaveRetryCount >= 3) {
            return;
        }

        ulong delay = 5000;
        if (state.liveSaveRetryCount == 1) {
            delay = 15000;
        } else if (state.liveSaveRetryCount == 2) {
            delay = 30000;
        }

        ulong due = GetTickCount64() + delay;
        if (due < state.nextRegularTimerTick) {
            state.liveSaveRetryTick = due;
            state.liveSaveRetryCount++;
        }
    }

    /**
     * EMAの履歴準備待ちだけを再試行する。集計時刻をまたいだときは通常の新足処理に任せる。
     */
    void retryEntryEma() {
        if (state.entryEmaRetryTick == 0 || GetTickCount64() < state.entryEmaRetryTick) {
            return;
        }

        state.entryEmaRetryTick = 0;
        if (!state.scoreSnapshotReady || state.pendingH1M5BarTime > 0 || state.entryCandidateM5BarTime <= 0
                || state.entryCandidateM5BarTime != iTime(_Symbol, PERIOD_M5, 0)
                || state.entryCandidateList == NULL || state.drawEntryCandidateList == NULL) {
            return;
        }

        if (!state.entryCandidateList.updateH1Ema(state.calculator,
                state.h1EmaProvider, state.entryCandidateM5BarTime)) {
            state.entryEmaRetryTick = GetTickCount64() + (ulong)liveH1RetrySeconds * 1000;
        }

        panels.refreshEntryContinuation();
        DrawChartRedrawBatch redrawBatch;
        bool drawn = state.drawEntryCandidateList.draw(state.entryCandidateList);
        panels.synchronizePairSelection(drawn);
    }

    /**
     * H1票・EMA取得待ち・保存再試行では短周期にし、通常集計の周期は維持する。
     */
    void updateLiveTimer() {
        ulong nowTick = GetTickCount64();
        int seconds = 1;
        if (state.nextRegularTimerTick > nowTick) {
            seconds = (int)((state.nextRegularTimerTick - nowTick + 999) / 1000);
        }

        if (state.pendingH1M5BarTime > 0 || state.entryEmaRetryTick > 0) {
            seconds = MathMin(seconds, liveH1RetrySeconds);
        }

        if (state.liveSaveRetryTick > 0) {
            int remaining = 1;
            if (state.liveSaveRetryTick > nowTick) {
                remaining = (int)((state.liveSaveRetryTick - nowTick + 999) / 1000);
            }

            seconds = MathMin(seconds, remaining);
        }

        if (seconds == state.liveTimerSeconds) {
            return;
        }

        if (!EventSetTimer(seconds)) {
            state.logger.error(__FUNCTION__, "EventSetTimer failed");

            return;
        }

        state.liveTimerSeconds = seconds;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_LIVE_MQH
