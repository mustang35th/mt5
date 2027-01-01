//+------------------------------------------------------------------+
//|                                           SqliteTimedRequest.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH
#define MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH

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
     * 接続・SQLがどちらも同じ場合に限り前回の要求を利用する。
     */
    int prepare(const int fromDatabase, const string fromSql) {
        this.started = GetMicrosecondCount();
        this.reused = this.request.getHandle() != INVALID_HANDLE
            && this.database == fromDatabase && this.sql == fromSql;
        if (!this.reused) {
            this.request.close();
            this.database = fromDatabase;
            this.sql = fromSql;
        }

        ResetLastError();

        return this.request.prepare(fromDatabase, fromSql);
    }

    /**
     * 失敗した要求は破棄する。SQLや保存内容は出力せず、遅延ログは要求ごとに毎分1回までとする。
     */
    void finish(const bool fromSuccess, const string fromOperation) {
        this.request.finish(fromSuccess);
        ulong now = GetMicrosecondCount();
        ulong elapsed = now - this.started;
        if (elapsed >= 100000 && (this.lastReport == 0 || now - this.lastReport >= 60000000)) {
            this.lastReport = now;
            Logger logger;
            logger.info(__FUNCTION__, StringFormat("Slow DB request. operation=%s reused=%d success=%d elapsedUs=%I64u",
                fromOperation, (int)this.reused, (int)fromSuccess, elapsed));
        }
    }

    /**
     * 接続と紐付いた要求を破棄する。
     */
    void close() {
        this.request.close();
        this.database = INVALID_HANDLE;
        this.sql = "";
        this.lastReport = 0;
    }

private:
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
};

#endif // MSTNG_DATABASE_SQLITE_TIMED_REQUEST_MQH
