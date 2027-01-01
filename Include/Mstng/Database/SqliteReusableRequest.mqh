//+------------------------------------------------------------------+
//|                                        SqliteReusableRequest.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_SQLITE_REUSABLE_REQUEST_MQH
#define MSTNG_SQLITE_REUSABLE_REQUEST_MQH

/**
 * 同一接続・同一SQL・同一バインド列のリクエストを再利用する。
 * DatabaseReset後も値は残るため、使用する列は毎回すべてバインドする。
 */
class SqliteReusableRequest {
public:
    /**
     * 初回実行まで準備を遅らせる。
     */
    SqliteReusableRequest() {
        this.database = INVALID_HANDLE;
        this.handle = INVALID_HANDLE;
    }

    /**
     * 所有するDAOの破棄時に解放する。
     */
    ~SqliteReusableRequest() {
        this.close();
    }

    /**
     * 未準備の場合はINVALID_HANDLEを返す。
     */
    int getHandle() const {
        return this.handle;
    }

    /**
     * 接続切替時は以前の要求を破棄する。同じ番号の再割当てに備え、所有元でも切断前に解放する。
     */
    int getHandleFor(const int fromDatabase) {
        if (this.handle != INVALID_HANDLE && this.database != fromDatabase) {
            this.close();
        }

        return this.handle;
    }

    /**
     * 接続とSQL本文が一致する場合のみ準備済み要求を再利用する。
     */
    int prepare(const int fromDatabase, const string fromSql) {
        if (this.handle != INVALID_HANDLE && (this.database != fromDatabase || this.sql != fromSql)) {
            this.close();
        }

        if (this.handle == INVALID_HANDLE) {
            this.sql = fromSql;
            this.database = fromDatabase;
            this.handle = DatabasePrepare(fromDatabase, fromSql);
        }

        return this.handle;
    }

    /**
     * 読み取り中のカーソルを閉じ、失敗時は次回再作成する。
     * リセットできなくても実行済みの書き込みは再実行しない。
     */
    void finish(const bool fromSuccess) {
        if (this.handle != INVALID_HANDLE && (!fromSuccess || !DatabaseReset(this.handle))) {
            this.close();
        }
    }

    /**
     * 接続終了・SQL変更前に解放する。
     */
    void close() {
        if (this.handle != INVALID_HANDLE) {
            DatabaseFinalize(this.handle);
            this.handle = INVALID_HANDLE;
        }

        this.database = INVALID_HANDLE;
        this.sql = "";
    }

private:
    /** 値をバインドする前のSQL。 */
    string sql;

    /** 準備時の接続。 */
    int database;

    /** 所有する準備済みリクエスト。 */
    int handle;
};

#endif // MSTNG_SQLITE_REUSABLE_REQUEST_MQH
