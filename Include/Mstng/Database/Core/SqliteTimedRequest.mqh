//+------------------------------------------------------------------+
//|                                           SqliteTimedRequest.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH
#define MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH

#include <Mstng\Database\Core\SqliteRequestStats.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 接続所有者ごとに固定SQLを再利用し、準備から結果取得までの遅延を記録する。
 * 全パラメーターを毎回バインドし、接続を閉じる前にcloseを呼び出す。
 */
class SqliteTimedRequest {
public:
    /**
     * 遅延通知の間隔を初期化する。
     */
    SqliteTimedRequest() {
        this.database = INVALID_HANDLE;
        this.lastReport = 0;
    }

    /**
     * 所有者の破棄時にも残りの計測結果を出力する。
     */
    ~SqliteTimedRequest() {
        this.close();
    }

    /**
     * 接続・SQLがどちらも同じ場合に限り前回の要求を利用する。
     */
    int prepare(const int fromDatabase, const string fromSql, const string fromOperation = "request") {
        if (this.database != fromDatabase || this.sql != fromSql) {
            this.close();
            this.database = fromDatabase;
            this.sql = fromSql;
        }

        this.operation = fromOperation;
        this.started = GetMicrosecondCount();
        this.reused = this.request.getHandle() != INVALID_HANDLE;
        ResetLastError();
        int handle = this.request.prepare(fromDatabase, fromSql);
        if (handle == INVALID_HANDLE) {
            this.prepareError = GetLastError();
            this.record(false, false, fromOperation, this.prepareError);
        }

        return handle;
    }

    /**
     * 失敗した要求は破棄する。SQLや保存内容は出力せず、遅延ログは要求ごとに毎分1回までとする。
     */
    void finish(const bool fromSuccess, const string fromOperation = "") {
        int errorCode = GetLastError();
        this.request.finish(fromSuccess);
        if (fromOperation != "") {
            this.operation = fromOperation;
        }

        this.record(true, fromSuccess, this.operation, errorCode);
    }

    /**
     * ログ出力前に退避した準備エラーを返す。
     */
    int getPrepareError() const {
        return this.prepareError;
    }

    /**
     * 接続と紐付いた要求を破棄する。
     */
    void close() {
        this.request.close();
        this.stats.close();
        this.database = INVALID_HANDLE;
        this.sql = "";
        this.lastReport = 0;
        this.prepareError = 0;
    }

private:
    /** SQLごとに固定の操作名。 */
    string operation;

    /** この操作の累計計測。 */
    SqliteRequestStats stats;

    /** 最後の準備失敗時のエラー番号。 */
    int prepareError;

    /** この接続だけで使う準備済み要求。 */
    SqliteReusableRequest request;

    /** 準備時の接続。 */
    int database;

    /** 値をバインドする前のSQL。 */
    string sql;

    /** 処理開始時刻（マイクロ秒）。 */
    ulong started;

    /** 直近の遅延通知時刻。 */
    ulong lastReport;

    /** 前回の要求を再利用した場合true。 */
    bool reused;

    /**
     * 集計ログの出力時間を対象の処理時間から除く。
     */
    void record(const bool fromPrepared, const bool fromSuccess, const string fromOperation, const int fromError) {
        ulong now = GetMicrosecondCount();
        this.stats.record(fromOperation, this.started, now, this.reused, fromPrepared, fromSuccess, fromError);
        ulong elapsed = now - this.started;
        if (elapsed >= 100000 && (this.lastReport == 0 || now - this.lastReport >= 60000000)) {
            this.lastReport = now;
            Logger logger;
            logger.info(__FUNCTION__, StringFormat("Slow DB request. operation=%s reused=%d success=%d elapsedUs=%I64u",
                fromOperation, (int)this.reused, (int)fromSuccess, elapsed));
        }
    }
};

#endif // MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH
