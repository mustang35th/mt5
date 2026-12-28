//+------------------------------------------------------------------+
//|                                      ZigZagElliotEventTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_EVENT_TIMING_MQH
#define MSTNG_ZIGZAG_ELLIOT_EVENT_TIMING_MQH

#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotGapActivity.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotGapTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ZigZagElliotTimerTiming.mqh>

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
        this.timer.deactivate();
        this.resetWindow();
        this.logged = false;
        this.lastLogEnd = 0;
        this.clearPending();
    }

    /**
     * 既存の計算イベントの入力から通常Timer待機中の出来高と未処理足を計測する。
     */
    void recordCalculation(const int fromTotal, const int fromPrevious, const datetime fromBar,
            const datetime &fromTimes[], const long &fromVolumes[], const datetime fromProcessed) {
        this.activity.observe(fromTotal, fromPrevious, fromBar, fromTimes, fromVolumes, fromProcessed);
    }

    /**
     * 計算イベント直後に同じ未処理本数を足の判定診断へ渡す。
     */
    int getPendingBars() {
        return this.activity.getPendingBars();
    }

    /**
     * 画面変更だけのTimerでは区切らず、通常更新の直前の状態を保存する。
     */
    void captureNormalTimer(const datetime fromLocal, const long fromOverdue, const ulong fromEntryTick = 0) {
        this.gaps.captureActivity(this.lastTimerLocal, this.lastAnalysisLocal, fromOverdue,
            this.activity.getTickDelta(), this.activity.getPendingBars(), fromEntryTick);
        this.lastTimerLocal = fromLocal;
        this.activity.beginWindow();
    }

    /**
     * 波動分析と描画まで進んだ場合だけ、次の空白診断の基準を更新する。
     */
    void recordAnalysis(const datetime fromLocal) {
        this.lastAnalysisLocal = fromLocal;
    }

    /**
     * 実行対象のあるタイマーだけ区間計測を開始する。入口からここまではotherMsに含める。
     */
    void beginTimer(const bool fromChartChange) {
        this.timer.beginTimer(fromChartChange);
    }

    /**
     * 直前の計測点から今回までを一つの区間にだけ加算する。
     * タイマー外の共通処理では時計を参照しない。
     */
    void markTimer(const ZigZagElliotTimerPhase fromPhase) {
        this.timer.markTimer(fromPhase);
    }

    /**
     * コントローラーのスコープ終了後に呼び、保留描画の反映を含むイベント全体を記録する。
     * @param fromNormalTimer 通常の1秒周期処理へ進んだTimer。画面変更だけの場合はfalse。
     */
    void record(const ZigZagElliotEventType fromType, const ulong fromStart,
            const ulong fromEnd, const bool fromNormalTimer) {
        if (fromType < elliotTimerEvent || fromType >= elliotDiagnosticEvent) {
            return;
        }

        if (fromEnd < fromStart || this.gaps.isReversed(fromStart)) {
            this.timer.deactivate();
            this.resetWindow();

            return;
        }

        ulong elapsed = fromEnd - fromStart;
        if (elapsed >= 100000) {
            this.slowCounts[fromType]++;
            if (fromType == elliotTimerEvent) {
                this.timer.addSlowTimer();
            }

            if (elapsed > this.slowMax[fromType]) {
                this.slowMax[fromType] = elapsed;
                if (fromType == elliotTimerEvent) {
                    this.timer.keepTimer(fromEnd, fromNormalTimer);
                }
            }
        }

        if (fromType == elliotTimerEvent) {
            this.timer.deactivate();
        }

        this.gaps.record(fromType, fromStart, fromEnd, fromNormalTimer);
    }

    /**
     * この診断の組み立て・出力時間だけを空白内訳へ追加する。遅延ログは再生成しない。
     */
    void recordDiagnostic(const ulong fromStart, const ulong fromEnd) {
        this.gaps.addWindow(elliotDiagnosticEvent, fromStart, fromEnd);
        this.lastLogEnd = fromEnd;
    }

    /**
     * 100ms以上のイベント、または5秒以上の空白を最大60秒に1回まとめて報告する。
     * gapの内訳は最大空白と同じ区間の値。イベント最大値と空白の内訳は合計しない。
     */
    string takeLog(const ulong fromNow) {
        if (this.logged && fromNow >= this.lastLogEnd && fromNow - this.lastLogEnd < 60000000) {
            return "";
        }

        bool pending = this.gaps.hasPending();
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
                    this.gaps.eventName((ZigZagElliotEventType)i), (long)this.slowCounts[i],
                    (double)this.slowMax[i] / 1000.0);
            }
        }

        if (this.slowCounts[elliotTimerEvent] > 0) {
            output += this.timer.buildTimerDetail(fromNow, this.slowMax[elliotTimerEvent]);
        }

        output += this.gaps.buildLog(fromNow);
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
    /** 通常Timer間のチャート入力の変化。 */
    ZigZagElliotGapActivity activity;

    /** 前回の通常Timer開始時刻。 */
    datetime lastTimerLocal;

    /** 直近で波動分析と描画が成功した時刻。 */
    datetime lastAnalysisLocal;

    /** タイマー内の区間別計測。 */
    ZigZagElliotTimerTiming timer;

    /** 通常タイマー間の空白計測。 */
    ZigZagElliotGapTiming gaps;

    /** 出力待ちの100ms以上のイベント件数。 */
    ulong slowCounts[elliotEventTypeCount];

    /** 出力待ちのイベント最大時間。 */
    ulong slowMax[elliotEventTypeCount];

    /** 診断を出力済みの場合true。 */
    bool logged;

    /** 診断出力の終了時刻。マイクロ秒。 */
    ulong lastLogEnd;

    /**
     * 時計逆行後に直前の集計基準を引き継がない。出力待ちの最大空白は保持する。
     */
    void resetWindow() {
        this.gaps.resetWindow();
        this.activity.reset();
        this.lastTimerLocal = 0;
        this.lastAnalysisLocal = 0;
    }

    /**
     * 出力済みの集計だけを消去し、途中の空白区間は保持する。
     */
    void clearPending() {
        this.timer.clearSlowTimers();
        ArrayInitialize(this.slowCounts, 0);
        ArrayInitialize(this.slowMax, 0);
        this.gaps.clearPending();
    }
};

#endif
