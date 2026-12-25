//+------------------------------------------------------------------+
//|                                       ElliotTimerMeasurement.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TIMER_MEASUREMENT_MQH
#define MSTNG_ELLIOT_TIMER_MEASUREMENT_MQH

#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>

/**
 * 1回のタイマー処理で入口から描画完了まで引き継ぐ計測情報。
 * 経過時間の計測と遅延判定で使用する時計を分けて保持する。
 */
struct ElliotTimerMeasurement {
    /** タイマー開始時刻（マイクロ秒）。 */
    ulong startMicroseconds;

    /** 遅延判定用の開始時刻（ミリ秒）。 */
    ulong entryTick;

    /** 今回の更新で分析を試みた場合true。 */
    bool analysisAttempted;

    /** 遅延復帰直後または高負荷時に、待機中の上下FIT確認と処理時間ラベルの反映を次回へ回す場合true。 */
    bool deferIdle;

    /** 描画完了前に診断ラベルの更新に要した時間（マイクロ秒）。 */
    ulong labelMicroseconds;

    /**
     * 入口で両方の時計を読み、今回の試行・延期状態を初期化する。
     */
    void start() {
        this.startMicroseconds = GetMicrosecondCount();
        this.entryTick = GetTickCount64();
        this.analysisAttempted = false;
        this.deferIdle = false;
        this.labelMicroseconds = 0;
    }

    /**
     * タイマー内で完了済みの処理だけを計測し、実行中の処理は中断しない。
     */
    bool isSlow() {
        return this.hasElapsed(ZZE_DISPLAY_BUDGET_MS);
    }

    /**
     * タイマー開始から指定したミリ秒以上経過したかを返す。
     */
    bool hasElapsed(const int fromBudgetMs) {
        ulong now = GetMicrosecondCount();

        return now >= this.startMicroseconds && now - this.startMicroseconds >= (ulong)fromBudgetMs * 1000;
    }
};

#endif // MSTNG_ELLIOT_TIMER_MEASUREMENT_MQH
