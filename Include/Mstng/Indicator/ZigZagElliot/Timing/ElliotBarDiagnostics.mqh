//+------------------------------------------------------------------+
//|                                         ElliotBarDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH
#define MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotPendingBarRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M1の同一足で集めた時刻と待機回数から期限切れの経過を分類する。
 * 全時間足共通の未処理足、補完履歴、直近の待機結果は呼出側が管理する。
 */
struct ElliotM1BarDiagnostics {
    /** 診断対象のM1開始時刻。 */
    datetime barTime;

    /** 初めて対象足を検知したサーバー時刻。 */
    datetime firstSeen;

    /** 初回検知の処理箇所。 */
    string firstSeenBy;

    /** 初回の波動分析開始時刻。 */
    datetime firstAnalysis;

    /** M1期限判定に使用した時刻。 */
    datetime decisionTime;

    /** 順位データ未取得による待機回数。 */
    int rankWaits;

    /** 足交代や時刻不一致による更新待機回数。 */
    int refreshWaits;

    /** 補正分析待ちの回数。 */
    int correctionWaits;

    /**
     * 初期化または対象足の変更時だけM1の計測を開始し直す。
     */
    void reset(const datetime fromBar, const datetime fromTime, const string fromSource) {
        this.barTime = fromBar;
        this.firstSeen = fromTime;
        this.firstSeenBy = fromSource;
        this.firstAnalysis = 0;
        this.decisionTime = 0;
        this.rankWaits = 0;
        this.refreshWaits = 0;
        this.correctionWaits = 0;
    }

    /**
     * 期限判定に使った時刻と同じ足の記録から、期限切れまでの経過を分類する。
     * 60秒未満での期限切れは順位差の対象M5枠が変わった場合だけ発生する。
     */
    string expiryReason() {
        datetime deadline = ElliotBarDecision::m1Deadline(this.barTime);
        if (this.decisionTime < deadline) {
            return "M5枠変更";
        }

        if (this.firstSeen >= deadline) {
            return "初回検知時";
        }

        if (this.firstAnalysis >= deadline) {
            return "初回分析開始時";
        }

        if (this.correctionWaits > 0 && this.rankWaits > 0) {
            return "順位・補正待ち後";
        }

        if (this.correctionWaits > 0) {
            return "補正待ち後";
        }

        if (this.rankWaits > 0) {
            return "順位待ち後";
        }

        if (this.refreshWaits > 0) {
            return "更新待ち後";
        }

        if (this.firstAnalysis <= 0) {
            return "記録不足";
        }

        return "分析開始後";
    }

    /**
     * OnCalculateで初めて見えたM1足だけを記録する。同じ足では時計を読み直さない。
     */
    void observeM1(const datetime fromBar) {
        if (fromBar > 0 && fromBar != this.barTime) {
            this.reset(fromBar, ElliotBarDecision::serverNow(), "CALCULATE");
        }
    }

    /**
     * 実際に波動分析を開始した最初の時刻を保持する。タイマーが先に足を検知する場合もある。
     */
    void beginM1Analysis(const datetime fromBar) {
        if (fromBar <= 0 || (this.barTime == fromBar && this.firstAnalysis > 0)) {
            return;
        }

        datetime now = ElliotBarDecision::serverNow();
        if (fromBar != this.barTime) {
            this.reset(fromBar, now, "ANALYSIS");
        }

        this.firstAnalysis = now;
    }

    /**
     * 判定に使った時刻を保持する。分析中に足が交代した場合は前足の分析時刻を引き継がない。
     */
    void recordM1Time(const datetime fromBar, const datetime fromDecisionTime) {
        if (fromBar != this.barTime) {
            this.reset(fromBar, fromDecisionTime, "ANALYSIS_END");
        }

        this.decisionTime = fromDecisionTime;
    }

    /**
     * 同じM1足で発生した待機だけを理由別に加算する。
     */
    void recordWait(const datetime fromCurrent, const ElliotUpdateResult fromResult) {
        if (fromCurrent <= 0 || this.barTime != fromCurrent) {
            return;
        }

        if (fromResult == updateRankDataWaiting) {
            this.rankWaits++;
        } else if (fromResult == updateRankRefreshWaiting) {
            this.refreshWaits++;
        } else if (fromResult == updateCorrectionWaiting) {
            this.correctionWaits++;
        }
    }

    /**
     * 表示とログのどちらも、対象足の判定時刻が記録された場合だけ詳細を使う。
     */
    bool hasDecision(const datetime fromBar) const {
        return this.barTime == fromBar && this.decisionTime > 0;
    }
};

/**
 * LIVEの未処理足と、処理済み時刻が進んだ際の中間足を区別して記録する。
 * M1の各時刻は端末での観測値であり、配信元のティック時刻や売買成立を推定しない。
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
        this.m1.reset(0, 0, "");
    }

    /**
     * OnCalculateで初めて見えたM1足だけを記録する。同じ足では時計を読み直さない。
     */
    void observeM1(const datetime fromBar) {
        this.m1.observeM1(fromBar);
    }

    /**
     * 実際に波動分析を開始した最初の時刻を保持する。タイマーが先に足を検知する場合もある。
     */
    void beginM1Analysis(const datetime fromBar) {
        this.m1.beginM1Analysis(fromBar);
    }

    /**
     * 判定に使った時刻を保持する。分析中に足が交代した場合は前足の分析時刻を引き継がない。
     */
    void recordM1Time(const datetime fromBar, const datetime fromDecisionTime) {
        this.m1.recordM1Time(fromBar, fromDecisionTime);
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

        if (!ElliotPendingBarRange::resolveSkipped(fromTimes, fromPrevious, fromCurrent, fromPending,
                this.firstSkipped, this.lastSkipped)) {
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
    void recordFallback(const datetime fromBar, const ulong fromGap, const string fromState, Logger &fromLogger,
            const bool fromAdvanceM1 = false) {
        if (this.fallbackBar == fromBar && this.fallbackState == fromState) {
            return;
        }

        this.fallbackBar = fromBar;
        this.fallbackState = fromState;
        string detail = StringFormat("CALCULATE_FALLBACK currentSrv=%s gapMs=%I64d state=%s",
            this.formatTime(fromBar), (long)fromGap, fromState);
        if (fromAdvanceM1) {
            detail += " reason=M1_DEADLINE";
        }

        fromLogger.info(__FUNCTION__, detail);
    }

    /**
     * 処理済み時刻が進む直前にだけ中間足を集計する。順位・補正・通知回数の復元待ちは確定させない。
     * 期限切れの現在足は中間足と別に扱い、観測と対象足が異なる場合は本数を不明とする。
     */
    void recordDecision(const datetime fromPrevious, const datetime fromCurrent,
            const ElliotUpdateResult fromResult, Logger &fromLogger) {
        bool retryM1 = ElliotUpdateStatus::shouldRetryM1(fromResult);
        if (retryM1 || fromResult == updateSignalRestoreWaiting) {
            if (retryM1) {
                this.m1.recordWait(fromCurrent, fromResult);
            }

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

    /**
     * LIVEのM1では期限に達した状況を表示し、それ以外は従来の表示を維持する。
     */
    string getExpiryText(const datetime fromBar) {
        if (!this.m1.hasDecision(fromBar)) {
            return ElliotUpdateStatus::getText(updateRankExpired);
        }

        return "M1期限切れ（" + this.m1.expiryReason() + "）";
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

    /** 現在のM1足だけに属する検知・分析・判定時刻と待機回数。 */
    ElliotM1BarDiagnostics m1;

    /**
     * 期限切れ時だけ同じ足の検知・分析・判定の時刻と待機回数を出力する。
     */
    string buildM1Detail() {
        return StringFormat(" firstSeenSrv=%s firstSeenBy=%s firstAnalysisSrv=%s decisionSrv=%s barAgeSec=%I64d rankWaits=%d refreshWaits=%d correctionWaits=%d expiryReason=%s",
            this.formatTime(this.m1.firstSeen), this.m1.firstSeenBy, this.formatTime(this.m1.firstAnalysis),
            this.formatTime(this.m1.decisionTime), (long)(this.m1.decisionTime - this.m1.barTime),
            this.m1.rankWaits, this.m1.refreshWaits, this.m1.correctionWaits, this.m1.expiryReason());
    }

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

        if (fromExpired && this.m1.hasDecision(fromCurrent)) {
            detail += this.buildM1Detail();
        }

        fromLogger.info(__FUNCTION__, detail);
    }
};

#endif // MSTNG_ELLIOT_BAR_DIAGNOSTICS_MQH
