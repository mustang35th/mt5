//+------------------------------------------------------------------+
//|                                           SqliteRequestStats.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_REQUEST_STATS_MQH
#define MSTNG_DATABASE_SQLITE_REQUEST_STATS_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 同じ所有者・同じSQLの呼出しを集計する。引数やSQL本文は記録しない。
 */
class SqliteRequestStats {
public:
    /**
     * 接続ごとの集計を初期化する。
     */
    SqliteRequestStats() {
        this.reset();
    }

    /**
     * 所有元の終了時に未報告分を出力する。
     */
    ~SqliteRequestStats() {
        this.close();
    }

    /**
     * 複数処理を含む操作の所要時間を記録する。SQL準備・再利用の集計とは分ける。
     */
    bool recordOperation(const string fromOperation, const ulong fromStarted, const bool fromSuccess) {
        this.operationOnly = true;
        this.record(fromOperation, fromStarted, GetMicrosecondCount(), false, true, fromSuccess, 0);

        return fromSuccess;
    }

    /**
     * 準備失敗も1回として記録する。要求の準備からリセットまでの時間を含む。
     */
    void record(const string fromOperation, const ulong fromStarted, const ulong fromNow,
            const bool fromReused, const bool fromPrepared, const bool fromSuccess, const int fromError) {
        if (this.calls == 0) {
            this.lastReport = fromStarted;
            this.operation = fromOperation;
        }

        ulong elapsed = fromNow - fromStarted;
        this.calls++;
        this.totalUs += elapsed;
        if (elapsed > this.maxUs) {
            this.maxUs = elapsed;
        }

        if (fromReused) {
            this.hits++;
        } else if (!fromPrepared) {
            this.prepareFailures++;
            this.prepareFailureUs += elapsed;
        }

        if (!fromSuccess) {
            this.failures++;
            if (fromError == ERR_DATABASE_BUSY) {
                this.busy++;
            } else if (fromError == ERR_DATABASE_LOCKED) {
                this.locked++;
            }
        }

        if (fromNow - this.lastReport >= 60000000) {
            this.report();
            this.lastReport = fromNow;
        }
    }

    /**
     * 未報告分を含む接続中の累計を出力し、次の接続へ持ち越さない。
     */
    void close() {
        if (this.calls > this.reportedCalls) {
            this.report();
        }

        this.reset();
    }

private:
    /** 操作単位の計測ではSQL単位の件数を表示しない。 */
    bool operationOnly;

    /** SQL本文を含まない固定の操作名。 */
    string operation;

    /** 準備を試みた回数（再利用を含む）。 */
    ulong calls;

    /** 準備済み要求を使った回数。 */
    ulong hits;

    /** 失敗した呼出し数。 */
    ulong failures;

    /** SQL準備の失敗数。 */
    ulong prepareFailures;

    /** SQL準備失敗までの累計時間。 */
    ulong prepareFailureUs;

    /** DBファイルの競合回数。 */
    ulong busy;

    /** テーブルの競合回数。 */
    ulong locked;

    /** 累計処理時間（マイクロ秒）。 */
    ulong totalUs;

    /** 最大処理時間（マイクロ秒）。 */
    ulong maxUs;

    /** 最後に集計を出力した時刻。 */
    ulong lastReport;

    /** 出力済みの呼出し数。 */
    ulong reportedCalls;

    /**
     * 初回準備を除く再準備回数には、エラー後の再試行を含める。
     */
    void report() {
        if (this.operationOnly) {
            Logger operationLogger;
            operationLogger.info(__FUNCTION__, StringFormat("DB operation. operation=%s calls=%I64u totalUs=%I64u "
                "maxUs=%I64u failures=%I64u", this.operation, this.calls, this.totalUs, this.maxUs, this.failures));
            this.reportedCalls = this.calls;

            return;
        }

        ulong prepares = this.calls - this.hits;
        double reusePercent = 100.0 * this.hits / this.calls;
        Logger logger;
        logger.info(__FUNCTION__, StringFormat("DB totals. operation=%s calls=%I64u totalUs=%I64u maxUs=%I64u "
            "hits=%I64u reusePct=%.2f prepares=%I64u reprepares=%I64u prepareFailures=%I64u prepareFailureUs=%I64u "
            "failures=%I64u busy=%I64u locked=%I64u", this.operation, this.calls, this.totalUs, this.maxUs,
            this.hits, reusePercent, prepares, prepares - 1, this.prepareFailures, this.prepareFailureUs,
            this.failures, this.busy, this.locked));
        this.reportedCalls = this.calls;
    }

    /**
     * 接続・SQLの切替時にカウンターを初期化する。
     */
    void reset() {
        this.operation = "";
        this.operationOnly = false;
        this.calls = 0;
        this.hits = 0;
        this.failures = 0;
        this.prepareFailures = 0;
        this.prepareFailureUs = 0;
        this.busy = 0;
        this.locked = 0;
        this.totalUs = 0;
        this.maxUs = 0;
        this.lastReport = 0;
        this.reportedCalls = 0;
    }
};

#endif // MSTNG_DATABASE_SQLITE_REQUEST_STATS_MQH
