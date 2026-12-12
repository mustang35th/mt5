//+------------------------------------------------------------------+
//|                                        SqliteReusableRequest.mqh |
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
     * 固定SQLを初回のみ準備する。
     */
    int prepare(const int fromDatabase, const string fromSql) {
        if (this.handle == INVALID_HANDLE) {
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
    }

private:
    /** 所有する準備済みリクエスト。 */
    int handle;
};

#endif // MSTNG_SQLITE_REUSABLE_REQUEST_MQH
