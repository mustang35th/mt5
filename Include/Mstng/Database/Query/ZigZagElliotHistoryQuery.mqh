//+------------------------------------------------------------------+
//|                                     ZigZagElliotHistoryQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_HISTORY_QUERY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_HISTORY_QUERY_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 履歴の読取専用接続・SQL照会とエラー通知を共通化する。
 * 接続の解放とキャッシュの有効期間は各Readerが管理する。
 */
class ZigZagElliotHistoryQuery {
public:
    /**
     * 画面表示名とログ上の識別名を設定する。
     */
    ZigZagElliotHistoryQuery(const string fromLabel, const string fromLogName, const string fromColumnError) {
        this.label = fromLabel;
        this.logName = fromLogName;
        this.columnError = fromColumnError;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * ファイルがない場合は新規作成せず、失敗時には接続を残さない。
     */
    SqliteDatabase *open(const string fromFileName, const bool fromUseCommonFolder, string &fromError) {
        fromError = "";
        if (fromFileName == "") {
            fromError = this.label + "ファイル名が指定されていません。";

            return NULL;
        }

        SqliteDatabase *database = new SqliteDatabase(fromFileName, fromUseCommonFolder);
        if (database == NULL || !database.openReadOnly()) {
            fromError = this.label + "を読み取り専用で開けません。";
            if (database != NULL) {
                delete database;
            }

            return NULL;
        }

        return database;
    }

    /**
     * DB操作直後のエラーを記録して利用者向けの理由を返す。
     */
    void databaseError(const string fromOperation, string &fromError) {
        int errorCode = GetLastError();
        this.logger.error(__FUNCTION__, StringFormat("%s history read failed. operation=%s error=%d",
            this.logName, fromOperation, errorCode));
        fromError = this.label + "の読み取りに失敗しました。";
    }

    /**
     * 一連の履歴検索を同じスナップショットで読み取る。
     */
    bool beginRead(const int fromHandle, const string fromOperation, string &fromError) {
        ResetLastError();
        if (!DatabaseExecute(fromHandle, "BEGIN")) {
            this.databaseError(fromOperation, fromError);

            return false;
        }

        return true;
    }

    /**
     * 読込または確定に失敗した場合は元のエラーを保持して取り消す。
     */
    bool finishRead(const int fromHandle, const bool fromSuccess, const string fromOperation, string &fromError) {
        if (fromSuccess) {
            ResetLastError();
            if (DatabaseExecute(fromHandle, "COMMIT")) {
                return true;
            }

            this.databaseError(fromOperation, fromError);
        }

        DatabaseExecute(fromHandle, "ROLLBACK");

        return false;
    }

    /**
     * 読み取り用のSQLを準備する。
     */
    int prepare(const int fromHandle, const string fromSql, string &fromError) {
        ResetLastError();
        int request = DatabasePrepare(fromHandle, fromSql);
        if (request == INVALID_HANDLE) {
            this.databaseError("prepare", fromError);
        }

        return request;
    }

    /**
     * 正常な終端と読取エラーを区別する。
     */
    bool readNext(const int fromRequest, bool &fromHasRow, string &fromError) {
        ResetLastError();
        fromHasRow = DatabaseRead(fromRequest);
        if (fromHasRow) {
            return true;
        }

        if (GetLastError() == ERR_DATABASE_NO_MORE_DATA) {
            return true;
        }

        this.databaseError("read next", fromError);

        return false;
    }

    /**
     * 固定テーブル名の列一覧をカンマ区切りで取得する。列がない場合はカンマのみ返す。
     */
    bool tableColumns(const int fromHandle, const string fromTable,
            string &fromColumns, string &fromError) {
        fromColumns = ",";
        int request = this.prepare(fromHandle, "PRAGMA table_info(" + fromTable + ")", fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = true;
        bool hasRow = false;
        while (true) {
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
                break;
            }
            if (!hasRow) {
                break;
            }

            string name = "";
            if (!SqliteColumnReader::readTextValue(request, 1, name)) {
                fromError = this.columnError;
                success = false;
                break;
            }

            fromColumns += name + ",";
        }

        DatabaseFinalize(request);

        return success;
    }

private:
    /** 画面上のDB名。 */
    string label;

    /** ログ用の履歴名。 */
    string logName;

    /** 列情報が不正な場合の表示文言。 */
    string columnError;

    /** 読取失敗の診断ロガー。 */
    Logger logger;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_HISTORY_QUERY_MQH
