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
        this.previousTimerEnd = 0;
        this.clearWindow();
    }

    /**
     * 復帰時の分析で前回情報が上書きされる前に、現在の空白区間へ紐付ける。
     */
    void captureActivity(const datetime fromPreviousTimer, const datetime fromPreviousAnalysis,
            const long fromOverdue, const long fromTickDelta, const int fromPendingBars) {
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
                    if (gap > this.peakGap) {
                        // 通常Timerの直前に残った待ち時間も含めて、同じ空白の内訳を確定する。
                        this.measureWait(fromType, fromStart);
                        this.peakGapDetail = this.windowDetail;
                        this.peakGap = gap;
                        this.peakGapEnd = fromStart;
                        this.peakEntryInterval = fromStart - this.previousTimerStart;
                        this.peakPreviousTimer = this.previousTimerEnd - this.previousTimerStart;
                        this.peakCurrentTimer = fromEnd - fromStart;
                        for (int i = 0; i < elliotEventTypeCount; i++) {
                            this.gapCounts[i] = this.windowCounts[i];
                            this.gapElapsed[i] = this.windowElapsed[i];
                            this.gapMax[i] = this.windowMax[i];
                        }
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
        string output = "";
        if (this.gapCount > 0) {
            ulong covered = 0;
            for (int i = 0; i < elliotEventTypeCount; i++) {
                covered += this.gapElapsed[i];
            }

            ulong unattributed = 0;
            if (this.peakGap >= covered) {
                unattributed = this.peakGap - covered;
            }

            ulong age = 0;
            if (fromNow >= this.peakGapEnd) {
                age = fromNow - this.peakGapEnd;
            }

            output += StringFormat(" gapCount=%I64d gapMs=%.1f coveredMs=%.1f unattributedMs=%.1f entryIntervalMs=%.1f previousTimerMs=%.1f currentTimerMs=%.1f gapAgeMs=%.1f",
                (long)this.gapCount, (double)this.peakGap / 1000.0, (double)covered / 1000.0,
                (double)unattributed / 1000.0, (double)this.peakEntryInterval / 1000.0,
                (double)this.peakPreviousTimer / 1000.0, (double)this.peakCurrentTimer / 1000.0,
                (double)age / 1000.0);
            output += this.buildGapDetail(fromNow);
            if (this.peakGapDetail.previousTimerLocal > 0) {
                string previousAnalysis = "-";
                if (this.peakGapDetail.previousAnalysisLocal > 0) {
                    previousAnalysis = TimeToString(this.peakGapDetail.previousAnalysisLocal, TIME_DATE | TIME_SECONDS);
                }

                output += StringFormat(" GapActivity(prevTimerLocal=%s prevAnalysisLocal=%s analysisOverdueMs=%I64d tickDelta=%I64d pendingBars=%d)",
                    TimeToString(this.peakGapDetail.previousTimerLocal, TIME_DATE | TIME_SECONDS), previousAnalysis,
                    this.peakGapDetail.analysisOverdueMs, this.peakGapDetail.tickDelta, this.peakGapDetail.pendingBars);
            }

            for (int i = 0; i < elliotEventTypeCount; i++) {
                if (this.gapCounts[i] > 0) {
                    output += StringFormat(" between%s(count=%I64d totalMs=%.1f maxMs=%.1f)",
                        this.eventName((ZigZagElliotEventType)i), (long)this.gapCounts[i],
                        (double)this.gapElapsed[i] / 1000.0, (double)this.gapMax[i] / 1000.0);
                }
            }
        }

        return output;
    }

    /**
     * 出力済みの集計だけを消去し、途中の空白区間は保持する。
     */
    void clearPending() {
        this.gapCount = 0;
        this.peakGap = 0;
        ZeroMemory(this.peakGapDetail);
        this.peakGapEnd = 0;
        this.peakEntryInterval = 0;
        this.peakPreviousTimer = 0;
        this.peakCurrentTimer = 0;
        ArrayInitialize(this.gapCounts, 0);
        ArrayInitialize(this.gapElapsed, 0);
        ArrayInitialize(this.gapMax, 0);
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

    /** ログ出力待ちの最大空白に対応する待ち時間。 */
    ZigZagElliotGapDetail peakGapDetail;

    /** 現在の空白区間内のイベント件数。 */
    ulong windowCounts[elliotEventTypeCount];

    /** 現在の空白区間内のイベント合計時間。 */
    ulong windowElapsed[elliotEventTypeCount];

    /** 現在の空白区間内のイベント最大時間。 */
    ulong windowMax[elliotEventTypeCount];

    /** 出力待ちの5秒以上の空白件数。 */
    ulong gapCount;

    /** 出力待ちの最大空白時間。 */
    ulong peakGap;

    /** 最大空白の終了時刻。今回の通常タイマー入口に一致する。 */
    ulong peakGapEnd;

    /** 最大空白に対応する通常タイマー入口間隔。 */
    ulong peakEntryInterval;

    /** 最大空白直前の通常タイマー処理時間。 */
    ulong peakPreviousTimer;

    /** 最大空白直後の通常タイマー処理時間。 */
    ulong peakCurrentTimer;

    /** 最大空白と同じ区間のイベント件数。 */
    ulong gapCounts[elliotEventTypeCount];

    /** 最大空白と同じ区間のイベント合計時間。 */
    ulong gapElapsed[elliotEventTypeCount];

    /** 最大空白と同じ区間のイベント最大時間。 */
    ulong gapMax[elliotEventTypeCount];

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
     * ログ出力時だけ整形する。終了からの経過時間で他チャートとの時間帯を照合できる。
     */
    string buildGapDetail(const ulong fromNow) {
        string detail = StringFormat(" GapDetail(timerWaitMaxMs=%.1f quietMaxMs=%.1f",
            (double)this.peakGapDetail.timerWaitMax / 1000.0, (double)this.peakGapDetail.quietMax / 1000.0);
        if (this.peakGapDetail.quietMax > 0) {
            ulong age = 0;
            if (fromNow >= this.peakGapDetail.quietEnd) {
                age = fromNow - this.peakGapDetail.quietEnd;
            }

            detail += StringFormat(" after=%s before=%s quietEndAgeMs=%.1f",
                this.eventName(this.peakGapDetail.previousEvent), this.eventName(this.peakGapDetail.nextEvent),
                (double)age / 1000.0);
        }

        return detail + ")";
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
