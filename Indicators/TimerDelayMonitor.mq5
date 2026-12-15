//+------------------------------------------------------------------+
//|                                            TimerDelayMonitor.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_type1   DRAW_NONE
#property indicator_label1  "TimerDelayHidden"

#include <Mstng\Log\Logger.mqh>

/** 100はミリ秒タイマー、1000は秒タイマーを使用する。 */
input int intervalMs = 100;

/** 計測の終了日時（端末ローカル時刻）。0の場合は開始から72時間。 */
input datetime stopAtLocal = 0;

/** 価格系列を参照せず、タイマー間に到着した計算イベントだけを数える。 */
struct TimerDelayWindow {
    /** 最後に集計を出力した単調時刻。 */
    ulong started;

    /** タイマーの到着回数。 */
    ulong calls;

    /** タイマー間隔の合計。 */
    ulong total;

    /** タイマー間隔の最大値。 */
    ulong maximum;

    /** 5秒以上の空白回数。 */
    ulong gaps;

    /** 計算イベントの合計。 */
    ulong calculations;

    /** 計算イベントの最大間隔。 */
    ulong calculateMax;

    /** 前回までのタイマー処理の最大所要時間。 */
    ulong handlerMax;
};

/** MT5の非表示バッファ。 */
double hiddenBuffer[];

/** チャート別のログ。 */
Logger monitorLogger(LOG_INFO);

/** 直近の集計区間。 */
TimerDelayWindow windowStats;

/** チャートと周期の識別子。 */
string monitorKey;

/** 前回のタイマー入口。初回は登録時刻。 */
ulong lastTimer;

/** 前回の計算入口。 */
ulong lastCalculate;

/** 前回のタイマー入口から届いた計算回数。 */
ulong pendingCalculations;

/** 現在のタイマー間隔内で終了した計算間隔の最大値。 */
ulong pendingMax;

/** 端末ローカル時刻での停止期限。 */
datetime deadline;

/** 計測中の場合true。 */
bool measuring;

/**
 * タイマーだけを登録する。チャートのオブジェクトとDBには触れない。
 */
int OnInit() {
    if (intervalMs != 100 && intervalMs != 1000) {
        return INIT_PARAMETERS_INCORRECT;
    }

    if (!SetIndexBuffer(0, hiddenBuffer, INDICATOR_DATA)) {
        return INIT_FAILED;
    }

    PlotIndexSetInteger(0, PLOT_SHOW_DATA, false);
    IndicatorSetString(INDICATOR_SHORTNAME, StringFormat("TimerDelayMonitor (%d ms)", intervalMs));
    monitorKey = StringFormat(" chart=%I64d intervalMs=%d", ChartID(), intervalMs);
    deadline = stopAtLocal;
    if (deadline == 0) {
        deadline = TimeLocal() + 72 * 3600;
    }

    if (TimeLocal() >= deadline) {
        return INIT_SUCCEEDED;
    }

    bool registered = false;
    if (intervalMs == 1000) {
        registered = EventSetTimer(1);
    } else {
        registered = EventSetMillisecondTimer(intervalMs);
    }

    if (!registered) {
        monitorLogger.error(__FUNCTION__, StringFormat("PROBE_ERROR%s error=%d", monitorKey, GetLastError()));

        return INIT_FAILED;
    }

    ZeroMemory(windowStats);
    lastCalculate = 0;
    pendingCalculations = 0;
    pendingMax = 0;
    lastTimer = GetMicrosecondCount();
    windowStats.started = lastTimer;
    measuring = true;
    monitorLogger.info(__FUNCTION__, "PROBE_START" + monitorKey + " until=" + TimeToString(deadline, TIME_DATE | TIME_SECONDS));

    return INIT_SUCCEEDED;
}

/**
 * ログ出力やチャート照会は行わず、到着間隔だけを記録する。
 */
int OnCalculate(const int fromRatesTotal, const int fromPrevCalculated, const int fromBegin, const double &fromPrice[]) {
    if (!measuring) {
        return fromRatesTotal;
    }

    ulong now = GetMicrosecondCount();
    if (lastCalculate > 0 && now >= lastCalculate) {
        pendingMax = MathMax(pendingMax, now - lastCalculate);
    }

    lastCalculate = now;
    pendingCalculations++;

    return fromRatesTotal;
}

/**
 * 到着時刻を先に固定し、空白発生時はその区間の計算回数を個別に記録する。
 */
void OnTimer() {
    if (!measuring) {
        return;
    }

    ulong now = GetMicrosecondCount();
    ulong elapsed = now - lastTimer;
    lastTimer = now;
    windowStats.calls++;
    windowStats.total += elapsed;
    windowStats.maximum = MathMax(windowStats.maximum, elapsed);
    windowStats.calculations += pendingCalculations;
    windowStats.calculateMax = MathMax(windowStats.calculateMax, pendingMax);

    if (elapsed >= 5000000) {
        windowStats.gaps++;
        monitorLogger.info(__FUNCTION__, StringFormat(
            "PROBE_GAP%s gapUs=%I64u calculate=%I64u calculateMaxUs=%I64u tickMs=%I64u",
            monitorKey, elapsed, pendingCalculations, pendingMax, GetTickCount64()));
    }

    pendingCalculations = 0;
    pendingMax = 0;
    if (TimeLocal() >= deadline) {
        stopMeasurement();

        return;
    }

    if (now - windowStats.started >= 60000000) {
        reportWindow(now);
    }

    windowStats.handlerMax = MathMax(windowStats.handlerMax, GetMicrosecondCount() - now);
}

/**
 * タイマー入口間隔の平均と最大値をマイクロ秒単位で記録する。
 * ログを出した処理自身の所要時間は次の区間に含める。
 */
void reportWindow(const ulong fromNow) {
    if (windowStats.calls == 0) {
        return;
    }

    monitorLogger.info(__FUNCTION__, StringFormat(
        "PROBE_WINDOW%s calls=%I64u meanUs=%I64u maxUs=%I64u gaps=%I64u calculate=%I64u calculateMaxUs=%I64u handlerMaxUs=%I64u tickMs=%I64u",
        monitorKey, windowStats.calls, windowStats.total / windowStats.calls, windowStats.maximum,
        windowStats.gaps, windowStats.calculations, windowStats.calculateMax, windowStats.handlerMax, GetTickCount64()));
    ZeroMemory(windowStats);
    windowStats.started = fromNow;
}

/**
 * 終了時に集計途中の記録を一度だけ出力する。
 */
void stopMeasurement() {
    if (!measuring) {
        return;
    }

    measuring = false;
    EventKillTimer();
    reportWindow(GetMicrosecondCount());
    monitorLogger.info(__FUNCTION__, "PROBE_STOP" + monitorKey);
}

/**
 * 取り外し時にタイマーを解除する。
 */
void OnDeinit(const int fromReason) {
    stopMeasurement();
}
