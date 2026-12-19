//+------------------------------------------------------------------+
//|                                            TimerDelayProbeEA.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

/** 取引、チャート操作、インジケーター呼出しを行わない独立タイマー。 */
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.00"
#property description "Timer diagnostics only. No orders or chart changes."

#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/** TimerDelayMonitorと同じ周期。100または1000ミリ秒。 */
input int intervalMs = 100;

/** 終了ローカル時刻。0は起動から72時間。 */
input datetime stopAtLocal = 0;

/** ログ出力先。 */
Logger probeLogger(LOG_INFO);

/** 集計区間。 */
struct ProbeWindow {
    /** 起点の単調時刻。 */
    ulong started;

    /** タイマー呼出回数。 */
    ulong calls;

    /** 最大到着間隔。 */
    ulong maximum;

    /** 5秒以上の空白件数。 */
    ulong gaps;

    /** 到着ティック数。 */
    ulong ticks;

    /** 前回までのハンドラー最大処理時間。 */
    ulong handlerMax;
};

/** 直近の集計値。 */
ProbeWindow stats;

/** タイマー登録済みか。 */
bool running;

/** 前回タイマー入口。 */
ulong lastEntry;

/** 前回タイマー以降のティック数。 */
ulong pendingTicks;

/** ローカル時刻の停止期限。 */
datetime deadline;

/** チャートと周期の識別子。 */
string probeKey;

/**
 * 実チャートで単独のタイマーを開始する。
 */
int OnInit() {
    if (Util::isStrategyTester() || (intervalMs != 100 && intervalMs != 1000)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    deadline = stopAtLocal;
    if (deadline == 0) {
        deadline = TimeLocal() + 72 * 3600;
    }

    if (TimeLocal() >= deadline) {
        return INIT_FAILED;
    }

    probeKey = StringFormat(" chart=%I64d intervalMs=%d", ChartID(), intervalMs);
    ResetLastError();
    if (intervalMs == 1000) {
        running = EventSetTimer(1);
    } else {
        running = EventSetMillisecondTimer(intervalMs);
    }

    if (!running) {
        probeLogger.error(__FUNCTION__, StringFormat("EA_TIMER_ERROR%s error=%d", probeKey, GetLastError()));

        return INIT_FAILED;
    }

    ZeroMemory(stats);
    pendingTicks = 0;
    lastEntry = GetMicrosecondCount();
    stats.started = lastEntry;
    probeLogger.info(__FUNCTION__, StringFormat("EA_TIMER_START%s tickMs=%I64u until=%s",
        probeKey, GetTickCount64(), TimeToString(deadline, TIME_DATE | TIME_SECONDS)));

    return INIT_SUCCEEDED;
}

/**
 * 価格取得を行わず、タイマー間のOnTick到着だけを数える。
 */
void OnTick() {
    if (running) {
        pendingTicks++;
    }
}

/**
 * タイマー入口間隔を計測し、5秒以上の空白は個別に出力する。
 */
void OnTimer() {
    if (!running) {
        return;
    }

    ulong now = GetMicrosecondCount();
    ulong elapsed = now - lastEntry;
    lastEntry = now;
    stats.calls++;
    stats.maximum = MathMax(stats.maximum, elapsed);
    stats.ticks += pendingTicks;

    if (elapsed >= 5000000) {
        stats.gaps++;
        probeLogger.info(__FUNCTION__, StringFormat("EA_TIMER_GAP%s gapUs=%I64u ticks=%I64u tickMs=%I64u",
            probeKey, elapsed, pendingTicks, GetTickCount64()));
    }

    pendingTicks = 0;
    if (TimeLocal() >= deadline) {
        stopProbe();

        return;
    }

    if (now - stats.started >= 60000000) {
        reportProbe(now);
    }

    stats.handlerMax = MathMax(stats.handlerMax, GetMicrosecondCount() - now);
}

/**
 * 1分間の実測値を出力し、次の集計区間へ進める。
 */
void reportProbe(const ulong fromNow) {
    if (stats.calls == 0) {
        return;
    }

    probeLogger.info(__FUNCTION__, StringFormat(
        "EA_TIMER_WINDOW%s calls=%I64u meanUs=%I64u maxUs=%I64u gaps=%I64u ticks=%I64u handlerMaxUs=%I64u tickMs=%I64u",
        probeKey, stats.calls, (fromNow - stats.started) / stats.calls, stats.maximum,
        stats.gaps, stats.ticks, stats.handlerMax, GetTickCount64()));
    ZeroMemory(stats);
    stats.started = fromNow;
}

/**
 * 二重出力を防ぎ、終了時の端数も残す。
 */
void stopProbe() {
    if (!running) {
        return;
    }

    running = false;
    EventKillTimer();
    reportProbe(GetMicrosecondCount());
    probeLogger.info(__FUNCTION__, StringFormat("EA_TIMER_STOP%s tickMs=%I64u", probeKey, GetTickCount64()));
}

/**
 * EAの取り外しや再初期化で計測を解除する。
 */
void OnDeinit(const int fromReason) {
    stopProbe();
}
