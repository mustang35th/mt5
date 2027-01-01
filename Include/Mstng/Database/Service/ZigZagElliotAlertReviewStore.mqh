//+------------------------------------------------------------------+
//|                                 ZigZagElliotAlertReviewStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_REVIEW_STORE_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_REVIEW_STORE_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteLookup.mqh>
#include <Mstng\Database\Core\SqliteTimedRequest.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>

/**
 * 確認状態とメモをAlert DBとは別のSQLiteファイルへ保存する。
 * Run UIDとAlert IDで区別し、別画面の更新はrevisionで検出する。
 */
class ZigZagElliotAlertReviewStore {
public:
    /**
     * 未接続で初期化する。
     */
    ZigZagElliotAlertReviewStore() { this.database = NULL; }

    /**
     * 所有するメモDBだけを解放する。
     */
    ~ZigZagElliotAlertReviewStore() { this.close(); }

    /**
     * 元DB名への固定サフィックスにより別ファイルへ接続する。ここでは作成しない。
     */
    void configure(const string fromAlertFile, const bool fromCommon) {
        this.close();
        this.database = new SqliteDatabase(fromAlertFile + ".review.sqlite", fromCommon);
    }

    /**
     * 接続を解放する。
     */
    void close() {
        if (this.database != NULL) {
            this.loadRequest.close();
            this.saveRequest.close();
            this.changesRequest.close();
            delete this.database;
            this.database = NULL;
        }
    }

    /**
     * 未保存は未確認・空メモ。取得失敗は未確認として扱わない。
     */
    bool load(const string fromRunUid, const long fromAlertId, int &fromStatus,
            string &fromNote, long &fromRevision, string &fromError) {
        fromStatus = 0;
        fromNote = "";
        fromRevision = 0;
        if (!this.ready(fromError) || !this.validKey(fromRunUid, fromAlertId, fromError)) {
            return false;
        }

        int request = this.loadRequest.prepare(this.database.getHandle(),
            "SELECT status,note,revision FROM alert_reviews WHERE run_uid=? AND alert_id=?", "review.load");
        if (request == INVALID_HANDLE) {
            return this.fail("読取準備", fromError, this.loadRequest.getPrepareError());
        }

        bool success = DatabaseBind(request, 0, fromRunUid) && DatabaseBind(request, 1, fromAlertId);
        if (success) {
            bool hasRow = false;
            success = SqliteLookup::readNext(request, hasRow);
            if (success && hasRow) {
                long status = -1;
                success = DatabaseColumnType(request, 0) == DATABASE_FIELD_TYPE_INTEGER
                    && DatabaseColumnLong(request, 0, status) && status >= 0 && status <= 2
                    && DatabaseColumnType(request, 1) == DATABASE_FIELD_TYPE_TEXT
                    && DatabaseColumnText(request, 1, fromNote) && StringLen(fromNote) <= 500
                    && DatabaseColumnType(request, 2) == DATABASE_FIELD_TYPE_INTEGER
                    && DatabaseColumnLong(request, 2, fromRevision) && fromRevision > 0;
                fromStatus = (int)status;
            }
        }

        int errorCode = GetLastError();
        this.loadRequest.finish(success);
        if (!success) {
            return this.fail("読取（保存値不正を含む）", fromError, errorCode);
        }

        return true;
    }

    /**
     * 状態0=未確認、1=確認済み、2=要確認。保存成功時だけrevisionを更新する。
     */
    bool save(const string fromRunUid, const long fromAlertId, const int fromStatus,
            const string fromNote, long &fromRevision, string &fromError) {
        if (!this.ready(fromError) || !this.validKey(fromRunUid, fromAlertId, fromError)) {
            return false;
        }

        if (fromStatus < 0 || fromStatus > 2 || StringLen(fromNote) > 500 || fromRevision < 0) {
            fromError = "確認状態が不正、またはメモが500文字を超えています。";
            return false;
        }

        int request = this.saveRequest.prepare(this.database.getHandle(), this.saveSql(), "review.save");
        if (request == INVALID_HANDLE) {
            return this.fail("保存準備", fromError, this.saveRequest.getPrepareError());
        }

        bool success = DatabaseBind(request, 0, fromRunUid) && DatabaseBind(request, 1, fromAlertId)
            && DatabaseBind(request, 2, fromStatus) && DatabaseBind(request, 3, fromNote)
            && DatabaseBind(request, 4, (long)TimeLocal()) && DatabaseBind(request, 5, fromRevision);
        if (success) {
            success = SqliteExecutor::executeDml(request);
        }

        int errorCode = GetLastError();
        this.saveRequest.finish(success);
        if (!success) {
            return this.fail("保存", fromError, errorCode);
        }

        request = this.changesRequest.prepare(this.database.getHandle(), SqliteExecutor::changesSql(), "review.changes");
        if (request == INVALID_HANDLE) {
            return this.fail("保存確認", fromError, this.changesRequest.getPrepareError());
        }

        long changes = 0;
        string operation = "";
        success = SqliteExecutor::readChanges(request, changes, operation);
        errorCode = GetLastError();
        this.changesRequest.finish(success);
        if (!success) {
            return this.fail("保存確認", fromError, errorCode);
        }

        if (changes != 1) {
            fromError = "別画面で更新されています。メモを控え「保存値に戻す」で最新を読み直してください。";
            return false;
        }

        fromRevision++;

        return true;
    }

    /**
     * 巡回用に同じRunの保存状態をID昇順で一括取得する。未保存IDは未確認。
     */
    bool loadStates(const string fromRunUid, long &fromIds[], int &fromStates[], string &fromError) {
        ArrayFree(fromIds);
        ArrayFree(fromStates);
        if (!this.ready(fromError) || fromRunUid == "") {
            return false;
        }

        int request = DatabasePrepare(this.database.getHandle(),
            "SELECT alert_id,status FROM alert_reviews WHERE run_uid=? ORDER BY alert_id");
        if (request == INVALID_HANDLE) {
            return this.fail("状態一覧準備", fromError);
        }

        bool success = DatabaseBind(request, 0, fromRunUid);
        while (success) {
            bool hasRow = false;
            success = SqliteLookup::readNext(request, hasRow);
            if (!success || !hasRow) {
                break;
            }

            long id = 0;
            long status = -1;
            if (DatabaseColumnType(request, 0) != DATABASE_FIELD_TYPE_INTEGER
                    || !DatabaseColumnLong(request, 0, id) || id <= 0
                    || DatabaseColumnType(request, 1) != DATABASE_FIELD_TYPE_INTEGER
                    || !DatabaseColumnLong(request, 1, status) || status < 0 || status > 2) {
                success = false;
                break;
            }

            int count = ArraySize(fromIds);
            if (ArrayResize(fromIds, count + 1, 128) != count + 1
                    || ArrayResize(fromStates, count + 1, 128) != count + 1) {
                success = false;
                break;
            }

            fromIds[count] = id;
            fromStates[count] = (int)status;
        }

        int errorCode = GetLastError();
        DatabaseFinalize(request);
        if (!success) {
            ArrayFree(fromIds);
            ArrayFree(fromStates);

            return this.fail("状態一覧読取", fromError, errorCode);
        }

        return true;
    }

private:
    /** メモの読取用の要求。 */
    SqliteTimedRequest loadRequest;

    /** メモの保存用の要求。 */
    SqliteTimedRequest saveRequest;

    /** 保存件数の確認用の要求。 */
    SqliteTimedRequest changesRequest;

    /** メモ専用の接続。 */
    SqliteDatabase *database;

    /**
     * メモ表だけを作成する。
     */
    string createSql() {
        return "CREATE TABLE IF NOT EXISTS alert_reviews (run_uid TEXT NOT NULL,alert_id INTEGER NOT NULL,"
            + "status INTEGER NOT NULL CHECK(status IN (0,1,2)),note TEXT NOT NULL,"
            + "updated_at INTEGER NOT NULL,revision INTEGER NOT NULL,PRIMARY KEY(run_uid,alert_id))";
    }

    /**
     * 読取後に他画面が更新した行は上書きしない。
     */
    string saveSql() {
        return "INSERT INTO alert_reviews(run_uid,alert_id,status,note,updated_at,revision) VALUES(?,?,?,?,?,1) "
            + "ON CONFLICT(run_uid,alert_id) DO UPDATE SET status=excluded.status,note=excluded.note,"
            + "updated_at=excluded.updated_at,revision=alert_reviews.revision+1 WHERE alert_reviews.revision=?";
    }

    /**
     * 専用接続を初回だけ開く。
     */
    bool ready(string &fromError) {
        fromError = "";
        if (this.database == NULL) {
            fromError = "メモDBが設定されていません。";
            return false;
        }

        if (this.database.isOpen()) {
            return true;
        }

        if (!this.database.open() || !DatabaseExecute(this.database.getHandle(), this.createSql())) {
            int errorCode = GetLastError();
            this.database.close();

            return this.fail("初期化", fromError, errorCode);
        }

        return true;
    }

    /**
     * 不明なRunへメモを関連付けない。
     */
    bool validKey(const string fromRunUid, const long fromAlertId, string &fromError) {
        if (fromRunUid == "" || fromAlertId <= 0) {
            fromError = "Run UIDまたはAlert IDが未記録のためメモを保存できません。";
            return false;
        }

        return true;
    }

    /**
     * メモ本文をログへ出さず、処理名とエラーだけを返す。
     */
    bool fail(const string fromOperation, string &fromError, const int fromCode = -1) {
        int errorCode = fromCode;
        if (errorCode == -1) {
            errorCode = GetLastError();
        }

        fromError = "メモDB " + fromOperation + "に失敗しました。error=" + IntegerToString(errorCode);

        return false;
    }
};

#endif
