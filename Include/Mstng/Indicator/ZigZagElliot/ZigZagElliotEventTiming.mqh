//+------------------------------------------------------------------+
//|                                      ZigZagElliotEventTiming.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_ZIGZAG_ELLIOT_EVENT_TIMING_MQH
#define MSTNG_ZIGZAG_ELLIOT_EVENT_TIMING_MQH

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
 * イベント全体の遅延と、通常タイマー間の空白を同じ単調増加時計で対応付ける。
 * 空白は前回の通常Timer処理終了から今回のTimer入口まで。今回Timer自身は含めない。
 * 通常待機・他プログラム・端末内部の待機はunattributedMsに残し、原因を推定しない。
 */
class ZigZagElliotEventTiming {
public:
    /**
     * 未計測で初期化する。
     */
    ZigZagElliotEventTiming() {
        this.reset();
    }

    /**
     * 再初期化時に時刻・保留ログ・途中の空白区間を破棄する。
     */
    void reset() {
        this.hasTimer = false;
        this.previousTimerStart = 0;
        this.previousTimerEnd = 0;
        this.logged = false;
        this.lastLogEnd = 0;
        this.clearWindow();
        this.clearPending();
    }

    /**
     * コントローラーのスコープ終了後に呼び、保留描画の反映を含むイベント全体を記録する。
     * @param fromNormalTimer 通常の1秒周期処理へ進んだTimer。画面変更だけのTimerはfalse。
     */
    void record(const ZigZagElliotEventType fromType, const ulong fromStart,
            const ulong fromEnd, const bool fromNormalTimer) {
        if (fromType < elliotTimerEvent || fromType >= elliotDiagnosticEvent) {
            return;
        }
        if (fromEnd < fromStart || (this.hasTimer && fromStart < this.previousTimerEnd)) {
            this.hasTimer = false;
            this.clearWindow();

            return;
        }

        ulong elapsed = fromEnd - fromStart;
        if (elapsed >= 1000000) {
            this.slowCounts[fromType]++;
            if (elapsed > this.slowMax[fromType]) {
                this.slowMax[fromType] = elapsed;
            }
        }

        if (fromType == elliotTimerEvent && fromNormalTimer) {
            if (this.hasTimer) {
                ulong gap = fromStart - this.previousTimerEnd;
                if (gap >= 5000000) {
                    this.gapCount++;
                    if (gap > this.peakGap) {
                        this.peakGap = gap;
                        this.peakGapEnd = fromStart;
                        this.peakEntryInterval = fromStart - this.previousTimerStart;
                        this.peakPreviousTimer = this.previousTimerEnd - this.previousTimerStart;
                        this.peakCurrentTimer = elapsed;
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
     * この診断の組み立て・出力時間だけを空白内訳へ追加する。遅延ログは再生成しない。
     */
    void recordDiagnostic(const ulong fromStart, const ulong fromEnd) {
        this.addWindow(elliotDiagnosticEvent, fromStart, fromEnd);
        this.lastLogEnd = fromEnd;
    }

    /**
     * 1秒以上のイベント、または5秒以上の空白を最大60秒に1回まとめて報告する。
     * gapの内訳は最大空白と同じ区間の値。イベント最大値と空白の内訳は合計しない。
     */
    string takeLog(const ulong fromNow) {
        if (this.logged && fromNow >= this.lastLogEnd && fromNow - this.lastLogEnd < 60000000) {
            return "";
        }

        bool pending = this.gapCount > 0;
        for (int i = 0; i < elliotEventTypeCount; i++) {
            pending = pending || this.slowCounts[i] > 0;
        }

        if (!pending) {
            return "";
        }

        string output = "EVENT_TIMING";
        for (int i = 0; i < elliotEventTypeCount; i++) {
            if (this.slowCounts[i] > 0) {
                output += StringFormat(" %s(count=%I64d maxMs=%.1f)",
                    this.eventName((ZigZagElliotEventType)i), (long)this.slowCounts[i],
                    (double)this.slowMax[i] / 1000.0);
            }
        }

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
            for (int i = 0; i < elliotEventTypeCount; i++) {
                if (this.gapCounts[i] > 0) {
                    output += StringFormat(" between%s(count=%I64d totalMs=%.1f maxMs=%.1f)",
                        this.eventName((ZigZagElliotEventType)i), (long)this.gapCounts[i],
                        (double)this.gapElapsed[i] / 1000.0, (double)this.gapMax[i] / 1000.0);
                }
            }
        }

        this.clearPending();
        this.logged = true;
        this.lastLogEnd = fromNow;

        return output;
    }

    /**
     * 画面変更・マウス移動・クリックを区別し、残りはその他のチャート操作とする。
     */
    static ZigZagElliotEventType chartEventType(const int fromId) {
        if (fromId == CHARTEVENT_MOUSE_MOVE) {
            return elliotMouseEvent;
        }
        if (fromId == CHARTEVENT_CLICK || fromId == CHARTEVENT_OBJECT_CLICK) {
            return elliotClickEvent;
        }
        if (fromId == CHARTEVENT_CHART_CHANGE) {
            return elliotChartChangeEvent;
        }

        return elliotOtherChartEvent;
    }

private:
    /** 通常タイマーの終了を一度記録した場合true。 */
    bool hasTimer;

    /** 前回の通常タイマー入口時刻。マイクロ秒。 */
    ulong previousTimerStart;

    /** 前回の通常タイマー処理終了時刻。マイクロ秒。 */
    ulong previousTimerEnd;

    /** 現在の空白区間内のイベント件数。 */
    ulong windowCounts[elliotEventTypeCount];

    /** 現在の空白区間内のイベント合計時間。 */
    ulong windowElapsed[elliotEventTypeCount];

    /** 現在の空白区間内のイベント最大時間。 */
    ulong windowMax[elliotEventTypeCount];

    /** 出力待ちの1秒以上のイベント件数。 */
    ulong slowCounts[elliotEventTypeCount];

    /** 出力待ちのイベント最大時間。 */
    ulong slowMax[elliotEventTypeCount];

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

    /** 診断を出力済みの場合true。 */
    bool logged;

    /** 診断出力の終了時刻。マイクロ秒。 */
    ulong lastLogEnd;

    /**
     * 通常Timer間に完了したイベントを記録する。初回Timer前の処理は含めない。
     */
    void addWindow(const ZigZagElliotEventType fromType, const ulong fromStart, const ulong fromEnd) {
        if (!this.hasTimer || fromEnd < fromStart || fromStart < this.previousTimerEnd) {
            return;
        }

        ulong elapsed = fromEnd - fromStart;
        this.windowCounts[fromType]++;
        this.windowElapsed[fromType] += elapsed;
        if (elapsed > this.windowMax[fromType]) {
            this.windowMax[fromType] = elapsed;
        }
    }

    /**
     * 次の通常Timerまでの区間集計を空にする。
     */
    void clearWindow() {
        ArrayInitialize(this.windowCounts, 0);
        ArrayInitialize(this.windowElapsed, 0);
        ArrayInitialize(this.windowMax, 0);
    }

    /**
     * 出力済みの集計だけを消去し、途中の空白区間は保持する。
     */
    void clearPending() {
        ArrayInitialize(this.slowCounts, 0);
        ArrayInitialize(this.slowMax, 0);
        this.gapCount = 0;
        this.peakGap = 0;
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
};

#endif
