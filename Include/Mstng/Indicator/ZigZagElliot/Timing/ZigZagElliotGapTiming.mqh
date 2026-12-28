//+------------------------------------------------------------------+
//|                                        ZigZagElliotGapTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_GAP_TIMING_MQH
#define MSTNG_ZIGZAG_ELLIOT_GAP_TIMING_MQH

/**
 * 最外側で計測するイベント種別。診断ログ出力は再帰報告せず、空白時間の内訳にだけ含める。
 */
enum ZigZagElliotEventType {
    elliotTimerEvent,
    elliotCalculateEvent,
    elliotMouseEvent,
    elliotClickEvent,
    elliotChartChangeEvent,
    elliotOtherChartEvent,
    elliotDiagnosticEvent,
    elliotEventTypeCount
};

/**
 * 通常タイマー間の最長の未計測区間と、すべてのOnTimerを対象にした最長の待ち時間。
 * 単位はマイクロ秒。両者の区間は重なるため合算しない。
 */
struct ZigZagElliotGapDetail {
    /** 計測イベントの終了から次の入口までの最長時間。 */
    ulong quietMax;

    /** 最長の未計測区間が終わった時刻。 */
    ulong quietEnd;

    /** 未計測区間の直前に終了したイベント。 */
    ZigZagElliotEventType previousEvent;

    /** 未計測区間の直後に開始したイベント。 */
    ZigZagElliotEventType nextEvent;

    /** OnTimerの処理終了から次のOnTimer入口までの最長時間。途中の他イベントも含む。 */
    ulong timerWaitMax;

    /** 端末間の照合に使う前回の通常タイマー入口。Windows起動後のミリ秒。 */
    ulong previousTick;

    /** 今回の通常タイマー入口。Windows起動後のミリ秒。 */
    ulong currentTick;

    /** 前回の通常Timer入口の端末ローカル時刻。 */
    datetime previousTimerLocal;

    /** 今回の通常Timer入口より前に波動分析と描画が成功した端末ローカル時刻。 */
    datetime previousAnalysisLocal;

    /** 今回の通常Timer入口での予定超過ミリ秒。未確定時は-1。 */
    long analysisOverdueMs;

    /** 区間内に観測したティック出来高の増分。不明時は-1。 */
    long tickDelta;

    /** 区間内の最終計算時点で処理済み足より新しい表示足数。不明時は-1。 */
    int pendingBars;
};

/**
 * ログ出力まで保持する通常タイマー間の最大空白時間と、その区間で測定した内訳。
 * 計測中の区間や出力待ちの件数とは別に扱う。
 */
struct ZigZagElliotGapSnapshot {
    /** ログ出力待ちの最大空白に対応する待ち時間。 */
    ZigZagElliotGapDetail detail;

    /** 出力待ちの最大空白時間。 */
    ulong duration;

    /** 最大空白の終了時刻。今回の通常タイマー入口に一致する。 */
    ulong endTime;

    /** 最大空白に対応する通常タイマー入口間隔。 */
    ulong entryInterval;

    /** 最大空白直前の通常タイマー処理時間。 */
    ulong previousTimer;

    /** 最大空白直後の通常タイマー処理時間。 */
    ulong currentTimer;

    /** 最大空白と同じ区間のイベント件数。 */
    ulong counts[elliotEventTypeCount];

    /** 最大空白と同じ区間のイベント合計時間。 */
    ulong elapsed[elliotEventTypeCount];

    /** 最大空白と同じ区間のイベント最大時間。 */
    ulong maximum[elliotEventTypeCount];
};

/**
 * 通常タイマー間に実行されたイベントと待ち時間を集計する。
 */
class ZigZagElliotGapTiming {
public:
    /**
     * 出力待ちの集計を維持し、次の通常タイマーから計測し直す。
     */
    void resetWindow() {
        this.hasTimer = false;
        this.previousTimerStart = 0;
        this.lastEntryTick = 0;
        this.previousTimerEnd = 0;
        this.clearWindow();
    }

    /**
     * 復帰時の分析で前回情報が上書きされる前に、現在の空白区間へ紐付ける。
     */
    void captureActivity(const datetime fromPreviousTimer, const datetime fromPreviousAnalysis,
            const long fromOverdue, const long fromTickDelta, const int fromPendingBars, const ulong fromEntryTick = 0) {
        this.windowDetail.previousTick = this.lastEntryTick;
        this.windowDetail.currentTick = fromEntryTick;
        this.lastEntryTick = fromEntryTick;

        this.windowDetail.previousTimerLocal = fromPreviousTimer;
        this.windowDetail.previousAnalysisLocal = fromPreviousAnalysis;
        this.windowDetail.analysisOverdueMs = fromOverdue;
        this.windowDetail.tickDelta = fromTickDelta;
        this.windowDetail.pendingBars = fromPendingBars;
    }

    /**
     * 直前のイベント終了よりも前に時刻が戻ったかを判定する。
     */
    bool isReversed(const ulong fromStart) {
        return this.hasTimer && fromStart < this.windowLastEnd;
    }

    /**
     * 通常タイマーで区間を区切り、それ以外のイベントは区間内に加算する。
     */
    void record(const ZigZagElliotEventType fromType, const ulong fromStart,
            const ulong fromEnd, const bool fromNormalTimer) {
        if (fromType == elliotTimerEvent && fromNormalTimer) {
            if (this.hasTimer) {
                ulong gap = fromStart - this.previousTimerEnd;
                if (gap >= 5000000) {
                    this.gapCount++;
                    if (gap > this.peak.duration) {
                        // 通常Timerの直前に残った待ち時間も含めて、同じ空白の内訳を確定する。
                        this.measureWait(fromType, fromStart);
                        this.keepPeak(gap, fromStart, fromEnd);
                    }
                }
            }

            this.previousTimerStart = fromStart;
            this.previousTimerEnd = fromEnd;
            this.hasTimer = true;
            this.clearWindow();
        } else {
            this.addWindow(fromType, fromStart, fromEnd);
        }
    }

    /**
     * 通常Timer間に完了したイベントを記録する。初回Timer前の処理は含めない。
     */
    void addWindow(const ZigZagElliotEventType fromType, const ulong fromStart, const ulong fromEnd) {
        if (!this.hasTimer || fromEnd < fromStart || fromStart < this.windowLastEnd) {
            return;
        }

        this.measureWait(fromType, fromStart);
        this.windowLastType = fromType;
        this.windowLastEnd = fromEnd;
        if (fromType == elliotTimerEvent) {
            this.windowLastTimerEnd = fromEnd;
        }

        ulong elapsed = fromEnd - fromStart;
        this.windowCounts[fromType]++;
        this.windowElapsed[fromType] += elapsed;
        if (elapsed > this.windowMax[fromType]) {
            this.windowMax[fromType] = elapsed;
        }
    }

    /**
     * 出力待ちの空白があるかを返す。
     */
    bool hasPending() {
        return this.gapCount > 0;
    }

    /**
     * 最大空白の内訳を既存のログ形式で返す。
     */
    string buildLog(const ulong fromNow) {
        if (!this.hasPending()) {
            return "";
        }

        string output = this.buildGapSummary(fromNow);
        output += this.buildGapDetail(fromNow);
        output += this.buildGapActivity();
        output += this.buildEventBreakdown();

        return output;
    }

    /**
     * 出力済みの集計だけを消去し、途中の空白区間は保持する。
     */
    void clearPending() {
        this.gapCount = 0;
        ZeroMemory(this.peak);
    }

    /**
     * ログ内のイベント名を返す。
     */
    string eventName(const ZigZagElliotEventType fromType) {
        switch (fromType) {
            case elliotTimerEvent: return "Timer";
            case elliotCalculateEvent: return "Calculate";
            case elliotMouseEvent: return "MouseMove";
            case elliotClickEvent: return "Click";
            case elliotChartChangeEvent: return "ChartChange";
            case elliotOtherChartEvent: return "OtherChart";
            case elliotDiagnosticEvent: return "Diagnostic";
            default: return "Unknown";
        }
    }

private:
    /** 通常タイマーの終了を一度記録した場合true。 */
    bool hasTimer;

    /** 前回の通常タイマー入口時刻。マイクロ秒。 */
    ulong previousTimerStart;

    /** 前回の通常タイマー入口の共通時計。 */
    ulong lastEntryTick;

    /** 前回の通常タイマー処理終了時刻。マイクロ秒。 */
    ulong previousTimerEnd;

    /** 直前のイベント種別。通常Timerの終了を起点にする。 */
    ZigZagElliotEventType windowLastType;

    /** 直前のイベントの終了時刻。 */
    ulong windowLastEnd;

    /** 早期終了・画面変更だけの回も含む直近のOnTimer終了時刻。 */
    ulong windowLastTimerEnd;

    /** 次の通常Timerまで計測中の待ち時間。 */
    ZigZagElliotGapDetail windowDetail;

    /** 現在の空白区間内のイベント件数。 */
    ulong windowCounts[elliotEventTypeCount];

    /** 現在の空白区間内のイベント合計時間。 */
    ulong windowElapsed[elliotEventTypeCount];

    /** 現在の空白区間内のイベント最大時間。 */
    ulong windowMax[elliotEventTypeCount];

    /** 出力待ちの5秒以上の空白件数。 */
    ulong gapCount;

    /** 出力待ちの最大空白と、その区間に対応する診断情報。 */
    ZigZagElliotGapSnapshot peak;

    /**
     * 最大空白を更新したときだけ、確定した区間全体を同時に退避する。
     */
    void keepPeak(const ulong fromGap, const ulong fromStart, const ulong fromEnd) {
        this.peak.detail = this.windowDetail;
        this.peak.duration = fromGap;
        this.peak.endTime = fromStart;
        this.peak.entryInterval = fromStart - this.previousTimerStart;
        this.peak.previousTimer = this.previousTimerEnd - this.previousTimerStart;
        this.peak.currentTimer = fromEnd - fromStart;

        for (int i = 0; i < elliotEventTypeCount; i++) {
            this.peak.counts[i] = this.windowCounts[i];
            this.peak.elapsed[i] = this.windowElapsed[i];
            this.peak.maximum[i] = this.windowMax[i];
        }
    }

    /**
     * 既存のイベント時刻から待ち時間を求める。同じ長さなら先に発生した区間を残す。
     */
    void measureWait(const ZigZagElliotEventType fromType, const ulong fromStart) {
        ulong quiet = fromStart - this.windowLastEnd;
        if (quiet > this.windowDetail.quietMax) {
            this.windowDetail.quietMax = quiet;
            this.windowDetail.quietEnd = fromStart;
            this.windowDetail.previousEvent = this.windowLastType;
            this.windowDetail.nextEvent = fromType;
        }

        if (fromType == elliotTimerEvent) {
            ulong wait = fromStart - this.windowLastTimerEnd;
            if (wait > this.windowDetail.timerWaitMax) {
                this.windowDetail.timerWaitMax = wait;
            }
        }
    }

    /**
     * 最大空白のうちイベントで説明できる時間と残りの時間、出力までの経過時間をまとめる。
     */
    string buildGapSummary(const ulong fromNow) {
        ulong covered = 0;
        for (int i = 0; i < elliotEventTypeCount; i++) {
            covered += this.peak.elapsed[i];
        }

        ulong unattributed = 0;
        if (this.peak.duration >= covered) {
            unattributed = this.peak.duration - covered;
        }

        ulong age = 0;
        if (fromNow >= this.peak.endTime) {
            age = fromNow - this.peak.endTime;
        }

        return StringFormat(" gapCount=%I64d gapMs=%.1f coveredMs=%.1f unattributedMs=%.1f entryIntervalMs=%.1f previousTimerMs=%.1f currentTimerMs=%.1f gapAgeMs=%.1f",
            (long)this.gapCount, (double)this.peak.duration / 1000.0, (double)covered / 1000.0,
            (double)unattributed / 1000.0, (double)this.peak.entryInterval / 1000.0,
            (double)this.peak.previousTimer / 1000.0, (double)this.peak.currentTimer / 1000.0,
            (double)age / 1000.0);
    }

    /**
     * ログ出力時だけ整形する。終了からの経過時間で他チャートとの時間帯を照合できる。
     */
    string buildGapDetail(const ulong fromNow) {
        string detail = StringFormat(" GapDetail(timerWaitMaxMs=%.1f quietMaxMs=%.1f",
            (double)this.peak.detail.timerWaitMax / 1000.0, (double)this.peak.detail.quietMax / 1000.0);
        if (this.peak.detail.quietMax > 0) {
            ulong age = 0;
            if (fromNow >= this.peak.detail.quietEnd) {
                age = fromNow - this.peak.detail.quietEnd;
            }

            detail += StringFormat(" after=%s before=%s quietEndAgeMs=%.1f",
                this.eventName(this.peak.detail.previousEvent), this.eventName(this.peak.detail.nextEvent),
                (double)age / 1000.0);
        }

        return detail + ")";
    }

    /**
     * 最大空白の直前に記録したタイマー・分析・ティックの状況を返す。
     */
    string buildGapActivity() {
        if (this.peak.detail.previousTimerLocal <= 0) {
            return "";
        }

        string previousAnalysis = "-";
        if (this.peak.detail.previousAnalysisLocal > 0) {
            previousAnalysis = TimeToString(this.peak.detail.previousAnalysisLocal, TIME_DATE | TIME_SECONDS);
        }

        string span = "";
        if (this.peak.detail.previousTick > 0 && this.peak.detail.currentTick >= this.peak.detail.previousTick) {
            span = StringFormat(" GapClock(startTickMs=%I64d endTickMs=%I64d)", (long)this.peak.detail.previousTick,
                (long)this.peak.detail.currentTick);
        }

        return StringFormat(" GapActivity(prevTimerLocal=%s prevAnalysisLocal=%s analysisOverdueMs=%I64d tickDelta=%I64d pendingBars=%d)",
            TimeToString(this.peak.detail.previousTimerLocal, TIME_DATE | TIME_SECONDS), previousAnalysis,
            this.peak.detail.analysisOverdueMs, this.peak.detail.tickDelta, this.peak.detail.pendingBars) + span;
    }

    /**
     * 最大空白の間に実行されたイベントだけを種別順に出力する。
     */
    string buildEventBreakdown() {
        string output = "";
        for (int i = 0; i < elliotEventTypeCount; i++) {
            if (this.peak.counts[i] > 0) {
                output += StringFormat(" between%s(count=%I64d totalMs=%.1f maxMs=%.1f)",
                    this.eventName((ZigZagElliotEventType)i), (long)this.peak.counts[i],
                    (double)this.peak.elapsed[i] / 1000.0, (double)this.peak.maximum[i] / 1000.0);
            }
        }

        return output;
    }

    /**
     * 次の通常Timerまでの区間集計を空にする。
     */
    void clearWindow() {
        this.windowLastType = elliotTimerEvent;
        this.windowLastEnd = this.previousTimerEnd;
        this.windowLastTimerEnd = this.previousTimerEnd;
        ZeroMemory(this.windowDetail);
        ArrayInitialize(this.windowCounts, 0);
        ArrayInitialize(this.windowElapsed, 0);
        ArrayInitialize(this.windowMax, 0);
    }
};

#endif
