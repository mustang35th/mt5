//+------------------------------------------------------------------+
//|                                               EaMonitorState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_MONITOR_STATE_MQH
#define MSTNG_EA_MONITOR_STATE_MQH

/**
 * 全通貨巡回の共通計測ログで参照する監視状態。
 */
struct EaMonitorState {
    /** 状態を集計したサーバー時刻。 */
    datetime serverTime;

    /** 登録通貨数。 */
    int symbolCount;

    /** 必要な価格履歴の準備が完了した通貨数。 */
    int historyReadyCount;

    /** WATCH通貨数。発注条件の成立数ではない。 */
    int watchingCount;

    /** 準備・分析待ち通貨数。 */
    int preparingCount;

    /** 新規停止通貨数。 */
    int stoppedCount;

    /** 管理対象取引数。実保有ポジション数とは異なる。 */
    int activeTradeCount;

    /** 処理を終えたTimer回数。 */
    ulong timerCount;

    /** 最後のTimer処理実時間。描画・定期ログは含めない。 */
    ulong lastTimerMicros;

    /** 最大Timer処理実時間。 */
    ulong maxTimerMicros;

    /** Tick起点の28通貨準備回数。 */
    ulong warmupCount;

    /** 直近の28通貨準備実時間。 */
    ulong lastWarmupMicros;

    /** 最大の28通貨準備実時間。 */
    ulong maxWarmupMicros;

    /** 全通貨の分析回数。 */
    ulong analysisCount;

    /** 全通貨で最後の分析実時間。 */
    ulong lastAnalysisMicros;

    /** 全通貨で最大の分析実時間。 */
    ulong maxAnalysisMicros;

    /** 通常保護巡回の直近開始間隔。Testerではテスト内時刻。 */
    ulong lastProtectionGapMs;

    /** 通常保護巡回の最大開始間隔。意図的な高速準備休止は除外。 */
    ulong maxProtectionGapMs;

    /** このEAが使用するメモリのMB値。 */
    long memoryMb;

    /**
     * 集計前に通貨数と計測値を初期化する。
     */
    void reset() {
        this.serverTime = 0;
        this.symbolCount = 0;
        this.historyReadyCount = 0;
        this.watchingCount = 0;
        this.preparingCount = 0;
        this.stoppedCount = 0;
        this.activeTradeCount = 0;
        this.timerCount = 0;
        this.lastTimerMicros = 0;
        this.maxTimerMicros = 0;
        this.warmupCount = 0;
        this.lastWarmupMicros = 0;
        this.maxWarmupMicros = 0;
        this.analysisCount = 0;
        this.lastAnalysisMicros = 0;
        this.maxAnalysisMicros = 0;
        this.lastProtectionGapMs = 0;
        this.maxProtectionGapMs = 0;
        this.memoryMb = 0;
    }
};

#endif // MSTNG_EA_MONITOR_STATE_MQH
