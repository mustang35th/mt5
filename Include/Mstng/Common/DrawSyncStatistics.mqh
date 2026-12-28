//+------------------------------------------------------------------+
//|                                           DrawSyncStatistics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_STATISTICS_MQH
#define MSTNG_DRAW_SYNC_STATISTICS_MQH

/** 波動ラベルの照合結果と集計配列の添字。 */
enum WaveReuseResult {
    waveReuseHit,
    waveReuseMissing,
    waveReuseLayout,
    waveReuseInput,
    waveReuseRequest,
    waveReuseCount
};

/** 同期取得のAPI別集計の添字。 */
enum DrawSyncApi {
    syncFindObject,
    syncObjectInteger,
    syncObjectString,
    syncChartInteger,
    syncChartDouble,
    syncCopyRates,
    syncBarShift,
    syncProject,
    syncInverse,
    syncApiCount
};

/** API別集計に続けて格納する呼出元別集計の添字。 */
enum DrawSyncOwner {
    syncOther = syncApiCount,
    syncPanel,
    syncStatistics,
    syncObservationStatus,
    syncWave,
    syncFit,
    syncAlerts,
    syncAxis,
    syncChangePrepare,
    syncChangeWave,
    syncChangeLayers,
    syncMetricCount
};

/**
 * 同期取得1項目分の回数と経過時間（マイクロ秒）。
 */
struct DrawSyncSample {
    /** 呼出回数。 */
    ulong calls;

    /** 合計時間。 */
    ulong totalUs;

    /** 最大時間。 */
    ulong maxUs;

    /** 最大待ちが発生したチャートプロパティ。対象外は-1。 */
    int peakProperty;

    /** プロパティ取得の直前に計測した描画命令数。 */
    ulong propertyWrites;
};

/**
 * 遅延ログ1区間の集計。APIと呼出元に同じ経過時間を加算し、
 * 描画フェーズの時間は独立して集計する。
 */
struct DrawSyncStatistics {
    /** 集計対象の最初の取得開始時刻。 */
    ulong started;

    /** 前回の同期取得以降の計測対象描画命令数。 */
    ulong pendingWrites;

    /** 最長の同期取得直前の描画命令数。 */
    ulong peakWrites;

    /** 最長の同期取得時間。 */
    ulong peakSyncUs;

    /** 最長時間を記録したAPI。 */
    int peakApi;

    /** 再利用を試みた時間足数。 */
    ulong frameChecks;

    /** 描画を再利用できた時間足数。 */
    ulong frameHits;

    /** 波動ごとの再利用成功・未登録・配置変更・入力変更・要求不一致の件数。 */
    ulong waveReuse[waveReuseCount];

    /** 画面外のため省略した価格逆変換数。 */
    ulong offscreenSkips;

    /** 日本時間軸と残り時間の存在確認数。 */
    ulong axisFinds;

    /** 保存観測の表示中の存在確認回数。 */
    ulong statusFinds;

    /** 可視範囲を再利用した描画イベント数。 */
    ulong rangeHits;

    /** 同期取得の遅延で見送った補助確認数。 */
    ulong syncDefers;

    /** 同一タイマー内の累積待ち時間で閾値に達した回数。 */
    ulong cumulativeLimits;

    /** 所有区分ごとのObjectFind呼出回数。 */
    ulong findCalls[syncMetricCount];

    /** 所有区分ごとのObjectFind累積待ち時間。 */
    ulong findUs[syncMetricCount];

    /** 表示範囲に変更のない通知回数。 */
    ulong unchangedViews;

    /** 上下FITが再描画を要求した回数。 */
    ulong fitChanges;

    /** API別・呼出元別の計測結果。 */
    DrawSyncSample samples[syncMetricCount];

    /**
     * ログの出力区間を切り替える。
     */
    void reset() {
        for (int i = 0; i < syncMetricCount; i++) {
            this.samples[i].calls = 0;
            this.samples[i].totalUs = 0;
            this.samples[i].maxUs = 0;
            this.samples[i].peakProperty = -1;
            this.samples[i].propertyWrites = 0;
        }

        ArrayInitialize(this.findCalls, 0);
        ArrayInitialize(this.findUs, 0);
        this.unchangedViews = 0;
        this.fitChanges = 0;
        this.started = 0;
        this.pendingWrites = 0;
        this.peakWrites = 0;
        this.peakSyncUs = 0;
        this.peakApi = 0;
        this.frameChecks = 0;
        this.frameHits = 0;
        ArrayInitialize(this.waveReuse, 0);
        this.offscreenSkips = 0;
        this.axisFinds = 0;
        this.statusFinds = 0;
        this.rangeHits = 0;
        this.syncDefers = 0;
        this.cumulativeLimits = 0;
    }

    /**
     * 描画命令を受け付けた回数を次の同期取得まで記録する。
     */
    void countWrite() {
        this.pendingWrites++;
    }

    /**
     * 時計が巻き戻った場合も直前の描画命令数を次の取得へ繰り越さない。
     */
    void recordApi(const int fromIndex, const DrawSyncOwner fromOwner, const ulong fromBefore, const ulong fromNow,
            const int fromProperty = -1) {
        ulong writes = this.pendingWrites;
        this.pendingWrites = 0;
        if (fromNow < fromBefore) {
            return;
        }

        if (this.started == 0) {
            this.started = fromBefore;
        }

        if (fromNow - fromBefore > this.peakSyncUs) {
            this.peakSyncUs = fromNow - fromBefore;
            this.peakWrites = writes;
            this.peakApi = fromIndex;
        }

        if (fromProperty >= 0 && fromNow - fromBefore > this.samples[fromIndex].maxUs) {
            this.samples[fromIndex].peakProperty = fromProperty;
            this.samples[fromIndex].propertyWrites = writes;
        }

        if (fromIndex == syncFindObject) {
            this.findCalls[fromOwner]++;
            this.findUs[fromOwner] += fromNow - fromBefore;
        }

        this.addSample(fromIndex, fromNow - fromBefore);
        this.addSample(fromOwner, fromNow - fromBefore);
    }

    /**
     * 画面変更区間はAPIのピークや描画命令数に混ぜない。
     */
    void recordPhase(const DrawSyncOwner fromPhase, const ulong fromStarted, const ulong fromNow) {
        if (fromNow < fromStarted) {
            return;
        }

        if (this.started == 0) {
            this.started = fromStarted;
        }

        this.addSample(fromPhase, fromNow - fromStarted);
    }

private:
    /**
     * 同じ計測値をAPIと最も内側の呼出元に一度ずつ加算する。
     */
    void addSample(const int fromIndex, const ulong elapsed) {
        this.samples[fromIndex].calls++;
        this.samples[fromIndex].totalUs += elapsed;
        if (elapsed > this.samples[fromIndex].maxUs) {
            this.samples[fromIndex].maxUs = elapsed;
        }
    }
};

#endif // MSTNG_DRAW_SYNC_STATISTICS_MQH
