//+------------------------------------------------------------------+
//|                                         ElliotBarDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH
#define MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH

#include <Mstng\Indicator\ZigZagElliot\ElliotUpdateResult.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * LIVEの未処理足と、処理済み時刻が進んだ際の中間足を区別して記録する。
 * チャート入力の時刻だけを参照し、過去のアラート成立有無は推定しない。
 */
class ElliotBarDiagnostics {
public:
    /**
     * チャート再初期化時に前回の観測と出力済み時刻を破棄する。
     */
    void reset() {
        this.previous = 0;
        this.current = 0;
        this.pending = -1;
        this.firstSkipped = 0;
        this.lastSkipped = 0;
        this.reportedBar = 0;
        this.reportedPrevious = 0;
        this.fallbackBar = 0;
        this.fallbackState = "";
        this.waitBar = 0;
        this.waitResult = updateNormal;
    }

    /**
     * 既存の未処理本数を利用し、現在足を除いた中間足の範囲を保持する。
     * 足交代や履歴再読込で更新し、同じ組み合わせの滞留は一度だけ通知する。
     */
    void observe(const datetime fromPrevious, const datetime fromCurrent, const int fromPending,
            const datetime &fromTimes[], const int fromPrevCalculated, Logger &fromLogger) {
        if (fromPrevCalculated > 0 && this.previous == fromPrevious && this.current == fromCurrent
                && this.pending == fromPending) {
            return;
        }

        this.previous = fromPrevious;
        this.current = fromCurrent;
        this.pending = fromPending;
        if (fromPrevious <= 0 || fromCurrent <= fromPrevious || fromPending < 2) {
            return;
        }

        int total = ArraySize(fromTimes);
        if (fromPending >= total) {
            this.pending = -1;
            return;
        }

        int newest = total - 1;
        int step = -1;
        if (ArrayGetAsSeries(fromTimes)) {
            newest = 0;
            step = 1;
        }

        this.firstSkipped = fromTimes[newest + (fromPending - 1) * step];
        this.lastSkipped = fromTimes[newest + step];
        if (fromTimes[newest] != fromCurrent || fromTimes[newest + fromPending * step] != fromPrevious
                || this.firstSkipped <= fromPrevious || this.firstSkipped > this.lastSkipped
                || this.lastSkipped >= fromCurrent) {
            this.pending = -1;
            return;
        }

        if (this.reportedBar == fromCurrent && this.reportedPrevious == fromPrevious) {
            return;
        }

        this.reportedBar = fromCurrent;
        this.reportedPrevious = fromPrevious;
        fromLogger.info(__FUNCTION__, StringFormat("BAR_PENDING previousSrv=%s currentSrv=%s pendingBars=%d",
            this.formatTime(fromPrevious), this.formatTime(fromCurrent), fromPending));
    }

    /**
     * 補完を試行した足と終了状態を記録する。同じ足の同一状態が続く間は再出力しない。
     */
    void recordFallback(const datetime fromBar, const ulong fromGap, const string fromState, Logger &fromLogger) {
        if (this.fallbackBar == fromBar && this.fallbackState == fromState) {
            return;
        }

        this.fallbackBar = fromBar;
        this.fallbackState = fromState;
        fromLogger.info(__FUNCTION__, StringFormat("CALCULATE_FALLBACK currentSrv=%s gapMs=%I64d state=%s",
            this.formatTime(fromBar), (long)fromGap, fromState));
    }

    /**
     * 処理済み時刻が進む直前にだけ中間足を集計する。順位・補正待ちは確定させない。
     * 期限切れの現在足は中間足と別に扱い、観測と対象足が異なる場合は本数を不明とする。
     */
    void recordDecision(const datetime fromPrevious, const datetime fromCurrent,
            const ElliotUpdateResult fromResult, Logger &fromLogger) {
        if (ElliotUpdateStatus::shouldRetryM1(fromResult)) {
            this.waitBar = fromCurrent;
            this.waitResult = fromResult;
            return;
        }

        if (!ElliotUpdateStatus::shouldMarkProcessed(fromResult)) {
            return;
        }

        bool expired = fromResult == updateRankExpired;
        int count = -1;
        if (fromPrevious > 0 && fromCurrent > fromPrevious && this.previous == fromPrevious
                && this.current == fromCurrent && this.pending > 0) {
            count = this.pending;
        }

        if (expired || (fromPrevious > 0 && fromCurrent > fromPrevious && count != 1)) {
            this.logDecision(fromPrevious, fromCurrent, count, expired, fromLogger);
        }

        this.waitBar = 0;
    }

private:
    /** 観測時の処理済み足の開始時刻。 */
    datetime previous;

    /** 観測した最新足の開始時刻。 */
    datetime current;

    /** 最新足を含む未処理本数。不明時は-1。 */
    int pending;

    /** 中間足の先頭時刻。 */
    datetime firstSkipped;

    /** 中間足の末尾時刻。 */
    datetime lastSkipped;

    /** 滞留ログを出力した最新足。 */
    datetime reportedBar;

    /** 滞留ログを出力した時点の処理済み足。 */
    datetime reportedPrevious;

    /** 最後に補完を試行したチャート足。 */
    datetime fallbackBar;

    /** 最後に記録した補完の終了状態。 */
    string fallbackState;

    /** 前回の確定以降に最後に待機した足。 */
    datetime waitBar;

    /** 最後に観測した待機状態。遅延原因を表すものではない。 */
    ElliotUpdateResult waitResult;

    /**
     * 端末のログ時刻と区別できるよう、足の時刻をサーバー日時で出力する。
     */
    string formatTime(const datetime fromTime) {
        if (fromTime <= 0) {
            return "-";
        }

        return TimeToString(fromTime, TIME_DATE | TIME_SECONDS);
    }

    /**
     * 通常の判定完了と期限切れを区別し、中間足がある場合だけその範囲を追加する。
     */
    void logDecision(const datetime fromPrevious, const datetime fromCurrent, const int fromCount,
            const bool fromExpired, Logger &fromLogger) {
        string result = "PROCESSED";
        if (fromExpired) {
            result = "EXPIRED";
        }

        int skipped = -1;
        if (fromCount > 0) {
            skipped = fromCount - 1;
        }

        string detail = StringFormat("BAR_DECISION previousSrv=%s currentSrv=%s pendingBars=%d skippedBars=%d result=%s",
            this.formatTime(fromPrevious), this.formatTime(fromCurrent), fromCount, skipped, result);
        if (skipped > 0) {
            detail += StringFormat(" firstSkippedSrv=%s lastSkippedSrv=%s",
                this.formatTime(this.firstSkipped), this.formatTime(this.lastSkipped));
        }

        if (this.waitBar > 0) {
            detail += StringFormat(" lastWaitSrv=%s lastWait=%s",
                this.formatTime(this.waitBar), ElliotUpdateStatus::getText(this.waitResult));
        }

        fromLogger.info(__FUNCTION__, detail);
    }
};

#endif // MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH
