//+------------------------------------------------------------------+
//|                                 CurrencyStrengthElliotTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_TIMING_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_TIMING_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>

/**
 * 通常チャートの処理時間の記録と表示。
 */
class CurrencyStrengthElliotTiming {
public:
    /**
     * 初期状態を設定する。
     */
    CurrencyStrengthElliotTiming() {
        this.resetLiveTiming();
    }

    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState) {
        this.state = GetPointer(fromState);
    }

    /**
     * LIVE診断値を未計測へ戻す。
     */
    void resetLiveTiming() {
        state.liveSaveStatus = "NOT_ATTEMPTED";
        state.liveBarSaved = false;
        state.liveSaveRetryTick = 0;
        state.liveSaveRetryCount = 0;
        this.liveTimingRevision = 0;
        this.liveCalculationMeasured = false;
        this.liveCalculationMilliseconds = 0.0;
        this.liveExecutionMilliseconds = 0.0;
        this.liveTimingStatus = currencyStrengthExecutionNotReady;
        this.liveTimerMeasured = false;
        this.liveTimerMilliseconds = 0.0;
        this.liveTimerHeaderMilliseconds = 0.0;
        this.maxLiveCalculationMilliseconds = 0.0;
        this.maxLiveExecutionMilliseconds = 0.0;
        this.maxLiveTimerMilliseconds = 0.0;
        this.maxLiveHeaderMilliseconds = 0.0;
        this.liveTimingLogged = false;
        this.lastLiveTimingLogTick = 0;
    }

    /**
     * タイマー内で実行が完了したか判別するための改訂番号を返す。
     */
    ulong revision() const {
        return this.liveTimingRevision;
    }

    /**
     * 集計を開始する前に前回の測定を解除する。
     */
    void beginExecution() {
        state.liveSaveStatus = "NOT_ATTEMPTED";
        this.liveCalculationMeasured = false;
        this.liveCalculationMilliseconds = 0.0;
    }

    /**
     * 確定票の準備を含む集計時間を記録する。
     */
    void recordCalculation(const ulong fromStarted) {
        this.liveCalculationMilliseconds =
            (double)(GetMicrosecondCount() - fromStarted) / 1000.0;
        this.maxLiveCalculationMilliseconds = MathMax(this.maxLiveCalculationMilliseconds, this.liveCalculationMilliseconds);
        this.liveCalculationMeasured = true;
    }

    /**
     * 再試行待ちを含めた実行結果を保持する。
     */
    void recordStatus(const CurrencyStrengthExecutionStatus fromStatus) {
        this.liveTimingStatus = fromStatus;
    }

    /**
     * H1の準備が済んだ実行だけを集計する。
     */
    void finishExecution(const ulong fromStarted, const string fromTrigger) {
        this.liveExecutionMilliseconds = (double)(GetMicrosecondCount() - fromStarted) / 1000.0;
        this.maxLiveExecutionMilliseconds = MathMax(this.maxLiveExecutionMilliseconds, this.liveExecutionMilliseconds);
        this.liveTimingRevision++;

        if (fromTrigger != "TIMER") {
            double headerMilliseconds = this.updateLiveTimingTooltip(fromTrigger);
            this.logLiveTiming(fromTrigger, headerMilliseconds);
        }
    }

    /**
     * タイマーの計測を完了し、更新があった回だけ診断を出力する。
     */
    void finishTimer(const ulong fromStarted, const ulong fromRevision) {
        double headerMilliseconds = 0.0;
        if (this.liveTimingRevision != fromRevision) {
            // このTimerの全体時間は、診断反映を終えてから次回表示用に保持する。
            headerMilliseconds = this.updateLiveTimingTooltip("TIMER");
        }

        this.liveTimerMilliseconds = (double)(GetMicrosecondCount() - fromStarted) / 1000.0;
        this.maxLiveTimerMilliseconds = MathMax(this.maxLiveTimerMilliseconds, this.liveTimerMilliseconds);
        this.liveTimerHeaderMilliseconds = headerMilliseconds;
        this.liveTimerMeasured = true;
        if (this.liveTimingRevision != fromRevision) {
            this.logLiveTiming("TIMER", headerMilliseconds);
        }
    }

private:
    /**
     * 直近実集計と直近完了Timerの計測値を既存ヘッダーの説明へ反映する。
     * Timer内から呼ぶ場合、Timer全体・同診断反映は前回完了分を表示する。
     *
     * @param fromTrigger INIT・TIMER・TICK・H1_RETRY・SAVE_RETRY。
     * @return 説明文の生成と反映にかかったミリ秒。
     */
    double updateLiveTimingTooltip(const string fromTrigger) {
        if (state.drawSnapshotHeader == NULL) {
            return 0.0;
        }

        ulong headerStartMicroseconds = GetMicrosecondCount();
        string calculationText = "--";
        if (this.liveCalculationMeasured) {
            calculationText = DoubleToString(this.liveCalculationMilliseconds, 1);
        }

        string timerText = "--";
        string timerHeaderText = "--";
        if (this.liveTimerMeasured) {
            timerText = DoubleToString(this.liveTimerMilliseconds, 1);
            timerHeaderText = DoubleToString(this.liveTimerHeaderMilliseconds, 1);
        }

        string tooltip = StringFormat(
            "集計 %sms / 更新全体 %.1fms\n直近完了Timer %sms / 同診断反映 %sms\n最終 %s %s / DB %s",
            calculationText, this.liveExecutionMilliseconds,
            timerText, timerHeaderText, fromTrigger, getLiveTimingResult(), state.liveSaveStatus
        );
        state.drawSnapshotHeader.updateTimingTooltip(tooltip);

        double headerMilliseconds = (double)(GetMicrosecondCount() - headerStartMicroseconds) / 1000.0;
        this.maxLiveHeaderMilliseconds = MathMax(this.maxLiveHeaderMilliseconds, headerMilliseconds);

        return headerMilliseconds;
    }

    /**
     * 実集計が発生した回だけ、最大60秒に1回のINFO診断を出力する。
     * Timer内では診断反映を含む計測完了後に呼び、ログ出力自体は計測しない。
     *
     * @param fromTrigger INIT・TIMER・TICK・H1_RETRY・SAVE_RETRY。
     * @param fromHeaderMilliseconds 今回の診断ヘッダー反映の所要ミリ秒。
     */
    void logLiveTiming(const string fromTrigger, const double fromHeaderMilliseconds) {
        ulong currentTick = GetTickCount64();
        if (this.liveTimingLogged && currentTick >= this.lastLiveTimingLogTick
                && currentTick - this.lastLiveTimingLogTick < 60000) {
            return;
        }

        this.liveTimingLogged = true;
        this.lastLiveTimingLogTick = currentTick;
        string calculationText = "--";
        if (this.liveCalculationMeasured) {
            calculationText = DoubleToString(this.liveCalculationMilliseconds, 1);
        }

        string timerText = "--";
        if (this.liveTimerMeasured) {
            timerText = DoubleToString(this.liveTimerMilliseconds, 1);
        }

        string calculationResult = "FAILED";
        if (this.liveCalculationMeasured && state.scoreSnapshotReady) {
            calculationResult = "SUCCEEDED";
        }

        state.logger.info(__FUNCTION__, StringFormat(
            "CSE_TIMING trigger=%s result=%s bar=%s calcMs=%s executeMs=%.1f completedTimerMs=%s headerMs=%.1f maxCalcMs=%.1f maxExecuteMs=%.1f maxTimerMs=%.1f maxHeaderMs=%.1f"
            " calc=%s save=%s validPairs=%d retry=%d",
            fromTrigger, getLiveTimingResult(),
            TimeToString(state.lastLiveAttemptM5BarTime, TIME_DATE | TIME_SECONDS),
            calculationText, this.liveExecutionMilliseconds, timerText, fromHeaderMilliseconds,
            this.maxLiveCalculationMilliseconds, this.maxLiveExecutionMilliseconds,
            this.maxLiveTimerMilliseconds, this.maxLiveHeaderMilliseconds,
            calculationResult, state.liveSaveStatus, state.calculator.validPairCount, state.liveSaveRetryCount
        ));
    }

    /** LIVEの直近実集計を識別する改訂番号。 */
    ulong liveTimingRevision;

    /** LIVEの直近calculateAtを計測済みの場合true。 */
    bool liveCalculationMeasured;

    /** LIVEの直近calculateAtの所要ミリ秒。 */
    double liveCalculationMilliseconds;

    /** LIVEの直近execute全体の所要ミリ秒。 */
    double liveExecutionMilliseconds;

    /** LIVEの直近executeの終了状態。 */
    CurrencyStrengthExecutionStatus liveTimingStatus;

    /** LIVEのTimer全体を計測済みの場合true。 */
    bool liveTimerMeasured;

    /** 診断反映を含む直近完了Timerの所要ミリ秒。 */
    double liveTimerMilliseconds;

    /** 直近完了Timer内の診断ヘッダー反映の所要ミリ秒。 */
    double liveTimerHeaderMilliseconds;

    /** 初期化後のLIVE集計時間の最大ミリ秒。 */
    double maxLiveCalculationMilliseconds;

    /** 初期化後のLIVE更新全体時間の最大ミリ秒。 */
    double maxLiveExecutionMilliseconds;

    /** 初期化後のLIVE Timer全体時間の最大ミリ秒。 */
    double maxLiveTimerMilliseconds;

    /** 初期化後のLIVE診断ヘッダー反映時間の最大ミリ秒。 */
    double maxLiveHeaderMilliseconds;

    /** LIVEの計測ログを出力済みの場合true。 */
    bool liveTimingLogged;

    /** LIVE計測ログを最後に出力した単調増加ミリ秒。 */
    ulong lastLiveTimingLogTick;

    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /**
     * 直近実集計の結果を診断用の文字列で返す。
     *
     * @return SUCCEEDED・NOT_READY・FAILED。
     */
    string getLiveTimingResult() {
        if (this.liveTimingStatus == currencyStrengthExecutionSucceeded) {
            return "SUCCEEDED";
        }

        if (this.liveTimingStatus == currencyStrengthExecutionNotReady) {
            return "NOT_READY";
        }

        return "FAILED";
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_TIMING_MQH
