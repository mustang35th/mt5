//+------------------------------------------------------------------+
//|                                      ZigZagElliotTimerTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TIMER_TIMING_MQH
#define MSTNG_ZIGZAG_ELLIOT_TIMER_TIMING_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetail.mqh>

/**
 * 直前の計測点からの経過時間を加算するタイマー処理区間。
 */
enum ZigZagElliotTimerPhase {
    timerSavedDisplay,
    timerChartChange,
    timerAuxiliary,
    timerUpdate,
    timerAnalysis,
    timerWaveDraw,
    timerStatus,
    timerPanel,
    timerViewCache,
    timerChartRedraw,
    timerDiagnostics,
    timerPhaseCount
};

/**
 * 診断区間内で100ms以上かかった全タイマーの処理時間を集計する。
 */
class ZigZagElliotSlowTimerTotals {
public:
    /**
     * 1回のタイマーで計測済みの区間を加算する。
     */
    void add(const ulong &fromElapsed[]) {
        for (int i = 0; i < timerPhaseCount; i++) {
            this.elapsed[i] += fromElapsed[i];
        }
    }

    /**
     * 次の診断区間に備えて累計を初期化する。
     */
    void clear() {
        ArrayInitialize(this.elapsed, 0);
    }

    /**
     * ログ出力時だけ累計をマイクロ秒で整形する。
     */
    string formatLog() {
        return StringFormat(" SlowTotal(analysisUs=%I64u drawUs=%I64u statusUs=%I64u panelUs=%I64u auxUs=%I64u updateUs=%I64u chartUs=%I64u savedUs=%I64u diagnosticsUs=%I64u)",
            this.elapsed[timerAnalysis], this.elapsed[timerWaveDraw], this.elapsed[timerStatus],
            this.elapsed[timerPanel] + this.elapsed[timerViewCache] + this.elapsed[timerChartRedraw],
            this.elapsed[timerAuxiliary], this.elapsed[timerUpdate], this.elapsed[timerChartChange],
            this.elapsed[timerSavedDisplay], this.elapsed[timerDiagnostics]);
    }

private:
    /** 区間別の累計マイクロ秒。 */
    ulong elapsed[timerPhaseCount];
};

/**
 * タイマー処理の区間を計測し、最大遅延時の内訳を保持する。
 */
class ZigZagElliotTimerTiming {
public:
    /**
     * 現在の区間計測を終了する。
     */
    void deactivate() {
        ElliotUpdateDetail::stop();
        this.timerActive = false;
    }

    /**
     * 実行対象のあるタイマーだけ区間計測を開始する。入口からここまではotherMsに含める。
     */
    void beginTimer(const bool fromChartChange) {
        ElliotUpdateDetail::begin();
        ArrayInitialize(this.timerElapsed, 0);
        this.timerHasChartChange = fromChartChange;
        this.redrawRequested = false;
        this.timerActive = true;
        this.timerPrevious = GetMicrosecondCount();
    }

    /**
     * 直前の計測点から今回までを一つの区間にだけ加算する。
     * タイマー外の共通処理では時計を参照しない。
     */
    void markTimer(const ZigZagElliotTimerPhase fromPhase) {
        if (!this.timerActive) {
            return;
        }

        ulong now = GetMicrosecondCount();
        if (now < this.timerPrevious) {
            this.timerActive = false;

            return;
        }

        if (fromPhase == timerChartRedraw) {
            this.redrawRequested = true;
        }

        this.timerElapsed[fromPhase] += now - this.timerPrevious;
        this.timerPrevious = now;
    }

    /**
     * 最大Timerと同じ回だけを保存する。早期終了した回には前回の値を使わない。
     */
    void keepTimer(const ulong fromEnd, const bool fromNormalTimer) {
        this.peakTimerEnd = fromEnd;
        this.peakTimerPath = "early";
        this.peakRedrawRequested = this.timerActive && this.redrawRequested;
        if (!this.timerActive) {
            ArrayInitialize(this.peakTimerElapsed, 0);
            ArrayInitialize(this.peakDetail, 0);

            return;
        }

        if (fromNormalTimer && this.timerHasChartChange) {
            this.peakTimerPath = "combined";
        } else if (fromNormalTimer) {
            this.peakTimerPath = "normal";
        } else if (this.timerHasChartChange) {
            this.peakTimerPath = "chart";
        }

        for (int i = 0; i < timerPhaseCount; i++) {
            this.peakTimerElapsed[i] = this.timerElapsed[i];
        }

        for (int i = 0; i < detailPartCount; i++) {
            this.peakDetail[i] = ElliotUpdateDetail::read(i);
        }
    }

    /**
     * 100ms以上のタイマー全件を処理別に加算する。最大の1件とは別に保持する。
     */
    void addSlowTimer() {
        if (!this.timerActive) {
            return;
        }

        this.slowTotals.add(this.timerElapsed);
    }

    /**
     * 診断区間を切り替える。
     */
    void clearSlowTimers() {
        this.slowTotals.clear();
    }

    /**
     * ログ出力時にだけ内訳を整形し、入口・終了など区間外の時間を残差で示す。
     */
    string buildTimerDetail(const ulong fromNow, const ulong fromMaximum) {
        ulong age = 0;
        if (fromNow >= this.peakTimerEnd) {
            age = fromNow - this.peakTimerEnd;
        }

        return StringFormat(" TimerDetail(path=%s ageMs=%.1f savedMs=%.1f chartMs=%.1f auxMs=%.1f updateMs=%.1f analysisMs=%.1f drawMs=%.1f statusMs=%.1f panelMs=%.1f diagnosticsMs=%.1f otherMs=%.1f)",
            this.peakTimerPath, (double)age / 1000.0,
            (double)this.peakTimerElapsed[timerSavedDisplay] / 1000.0,
            (double)this.peakTimerElapsed[timerChartChange] / 1000.0,
            (double)this.peakTimerElapsed[timerAuxiliary] / 1000.0,
            (double)this.peakTimerElapsed[timerUpdate] / 1000.0,
            (double)this.peakTimerElapsed[timerAnalysis] / 1000.0,
            (double)this.peakTimerElapsed[timerWaveDraw] / 1000.0,
            (double)this.peakTimerElapsed[timerStatus] / 1000.0,
            (double)this.getPanelTotal() / 1000.0,
            (double)this.peakTimerElapsed[timerDiagnostics] / 1000.0, (double)this.getOtherTime(fromMaximum) / 1000.0)
            + this.buildDrawFinishDetail() + this.buildUpdateDetail() + this.buildChartChangeDetail()
            + this.slowTotals.formatLog();
    }

private:
    /** 最長タイマーの内訳。既存の合計には加算しない。 */
    ulong peakDetail[detailPartCount];

    /**
     * 保存はアラート実行、状態欄はパネル復元または保存表示と重なるため独立した内訳にする。
     */
    string buildUpdateDetail() {
        return StringFormat(" UpdateDetail(analysisPrepareMs=%.1f strengthWaitMs=%.1f alertDecisionMs=%.1f alertSaveMs=%.1f alertDisplayMs=%.1f panelRestoreMs=%.1f statusRestoreMs=%.1f)",
            (double)this.peakDetail[detailAnalysisPrepare] / 1000.0,
            (double)this.peakDetail[detailStrengthWait] / 1000.0,
            (double)this.peakDetail[detailAlertDecision] / 1000.0,
            (double)this.peakDetail[detailAlertSave] / 1000.0,
            (double)this.peakDetail[detailAlertDisplay] / 1000.0,
            (double)this.peakDetail[detailPanelRestore] / 1000.0,
            (double)this.peakDetail[detailStatusRestore] / 1000.0);
    }

    /**
     * 最長タイマーで画面変更に使った時間の内訳。chartMsと重なるため合計には加算しない。
     */
    string buildChartChangeDetail() {
        if (this.peakTimerElapsed[timerChartChange] == 0) {
            return "";
        }

        return StringFormat(" ChartChangeDetail(prepareMs=%.1f viewMs=%.1f fitMs=%.1f horizontalMs=%.1f wavesMs=%.1f layersMs=%.1f)",
            (double)this.peakDetail[detailChangePrepare] / 1000.0,
            (double)this.peakDetail[detailChangeView] / 1000.0,
            (double)this.peakDetail[detailChangeFit] / 1000.0,
            (double)this.peakDetail[detailChangeHorizontal] / 1000.0,
            (double)this.peakDetail[detailChangeWaves] / 1000.0,
            (double)this.peakDetail[detailChangeLayers] / 1000.0);
    }

    /**
     * 最大遅延時に計測した全区間の合計をマイクロ秒で返す。
     */
    ulong getMeasuredTime() {
        ulong measured = 0;
        for (int i = 0; i < timerPhaseCount; i++) {
            measured += this.peakTimerElapsed[i];
        }

        return measured;
    }

    /**
     * 計測区間の外で経過した時間を返す。差が負になるときは0とする。
     */
    ulong getOtherTime(const ulong fromMaximum) {
        ulong measured = this.getMeasuredTime();
        if (fromMaximum < measured) {
            return 0;
        }

        return fromMaximum - measured;
    }

    /**
     * 従来のpanelMsに相当する3区間の合計。計測済み時間には二重加算しない。
     */
    ulong getPanelTotal() {
        return this.peakTimerElapsed[timerPanel] + this.peakTimerElapsed[timerViewCache]
            + this.peakTimerElapsed[timerChartRedraw];
    }

    /**
     * 描画終了時の内訳とチャート再描画の有無を整形する。
     */
    string buildDrawFinishDetail() {
        return StringFormat(" DrawFinish(panelDrawMs=%.1f viewCacheMs=%.1f chartRedrawMs=%.1f redrawRequested=%d)",
            (double)this.peakTimerElapsed[timerPanel] / 1000.0,
            (double)this.peakTimerElapsed[timerViewCache] / 1000.0,
            (double)this.peakTimerElapsed[timerChartRedraw] / 1000.0, (int)this.peakRedrawRequested);
    }

    /** 今回のタイマーで区間計測中の場合true。 */
    bool timerActive;

    /** 今回のタイマーで画面変更を処理する場合true。 */
    bool timerHasChartChange;

    /** 今回の描画終了でChartRedrawを呼んだ場合true。 */
    bool redrawRequested;

    /** 最大遅延の回のチャート再描画有無。 */
    bool peakRedrawRequested;

    /** 直前の区間境界の時刻。マイクロ秒。 */
    ulong timerPrevious;

    /** 今回のタイマーの区間別経過時間。マイクロ秒。 */
    ulong timerElapsed[timerPhaseCount];

    /** 低速タイマーだけの区間累計マイクロ秒。 */
    ZigZagElliotSlowTimerTotals slowTotals;

    /** 未出力の最大タイマーと同じ回の区間別経過時間。マイクロ秒。 */
    ulong peakTimerElapsed[timerPhaseCount];

    /** 最大タイマーの終了時刻。マイクロ秒。 */
    ulong peakTimerEnd;

    /** 最大タイマーで実行した更新の種別。 */
    string peakTimerPath;
};

#endif
