//+------------------------------------------------------------------+
//|                                               SqliteDatabase.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_SQLITE_DATABASE_MQH
#define MSTNG_DATABASE_SQLITE_DATABASE_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * SQLiteデータベースの接続を管理するクラス。
 *
 * データベースハンドルのオープンとクローズを担当する。
 */
class SqliteDatabase {
public:
    /**
     * データベースファイル名と共有フォルダ使用有無を指定して初期化する。
     *
     * @param fromFileName データベースファイル名。
     * @param fromUseCommonFolder 共有フォルダを使用する場合はtrue。
     */
    SqliteDatabase(
        const string fromFileName,
        const bool fromUseCommonFolder = true
    ) {
        this.fileName = fromFileName;
        this.useCommonFolder = fromUseCommonFolder;
        this.databaseHandle = INVALID_HANDLE;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * デストラクタ。
     */
    ~SqliteDatabase() {
        this.close();
    }

    /**
     * データベースを開く。存在しない場合は作成する。
     *
     * @return オープンに成功した場合はtrue。
     */
    bool open() {
        if (this.isOpen()) {
            return true;
        }

        uint flags = DATABASE_OPEN_READWRITE | DATABASE_OPEN_CREATE;

        if (this.useCommonFolder) {
            flags = flags | DATABASE_OPEN_COMMON;
        }

        ulong started = GetMicrosecondCount();
        ResetLastError();
        this.databaseHandle = DatabaseOpen(this.fileName, flags);

        return this.reportOpen(false, started, __FUNCTION__);
    }

    /**
     * 読取専用のハンドルを取得する。接続の所有者がDatabaseCloseで解放する。
     */
    static int openReadOnlyHandle(const string fromFileName, const bool fromCommon) {
        uint flags = DATABASE_OPEN_READONLY;
        if (fromCommon) {
            flags |= DATABASE_OPEN_COMMON;
        }

        ResetLastError();

        return DatabaseOpen(fromFileName, flags);
    }

    /**
     * データベースを読み取り専用で開く。
     *
     * 存在しないデータベースファイルは作成しない。
     *
     * @return オープンに成功した場合はtrue。
     */
    bool openReadOnly() {
        if (this.isOpen()) {
            return true;
        }

        ulong started = GetMicrosecondCount();
        this.databaseHandle = openReadOnlyHandle(this.fileName, this.useCommonFolder);

        return this.reportOpen(true, started, __FUNCTION__);
    }

    /**
     * データベースを閉じる。
     */
    void close() {
        if (!this.isOpen()) {
            return;
        }

        int closedHandle = this.databaseHandle;
        this.databaseHandle = INVALID_HANDLE;

        ResetLastError();
        DatabaseClose(closedHandle);

        int errorCode = GetLastError();

        if (errorCode != 0) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "DatabaseClose failed. fileName=%s error=%d",
                    this.fileName,
                    errorCode
                )
            );

            return;
        }

        this.logger.info(
            __FUNCTION__,
            StringFormat("Database closed. fileName=%s", this.fileName)
        );
    }

    /**
     * データベースがオープン済みか判定する。
     *
     * @return オープン済みの場合はtrue。
     */
    bool isOpen() const {
        return this.databaseHandle != INVALID_HANDLE;
    }

    /**
     * データベースハンドルを取得する。
     *
     * @return データベースハンドル。
     */
    int getHandle() const {
        return this.databaseHandle;
    }

    /**
     * 他接続のコミットで変わる更新番号を同一接続内で比較する。取得失敗時は0を返す。
     */
    static long readDataVersion(const int fromHandle) {
        int request = DatabasePrepare(fromHandle, "PRAGMA data_version");
        if (request == INVALID_HANDLE) {
            return 0;
        }

        long version = 0;
        if (!DatabaseRead(request) || !DatabaseColumnLong(request, 0, version)) {
            version = 0;
        }

        DatabaseFinalize(request);

        return version;
    }

    /**
     * データベースファイル名を取得する。
     *
     * @return データベースファイル名。
     */
    string getFileName() const {
        return this.fileName;
    }

    /**
     * 共有フォルダを使用するか判定する。
     *
     * @return 共有フォルダを使用する場合はtrue。
     */
    bool isCommonFolder() const {
        return this.useCommonFolder;
    }

private:
    /**
     * 接続時の情報と所要時間を1行で記録する。失敗時は計測前にエラーを退避する。
     */
    bool reportOpen(const bool fromReadOnly, const ulong fromStarted, const string fromMethodName) {
        int errorCode = GetLastError();
        ulong elapsed = GetMicrosecondCount() - fromStarted;
        string mode = "";
        if (fromReadOnly) {
            mode = " readOnly=1";
        }

        if (this.databaseHandle == INVALID_HANDLE) {
            this.logger.error(fromMethodName, StringFormat("DatabaseOpen failed. fileName=%s%s error=%d elapsedUs=%I64u",
                this.fileName, mode, errorCode, elapsed));

            return false;
        }

        this.logger.info(fromMethodName, StringFormat("Database opened. fileName=%s common=%d%s elapsedUs=%I64u",
            this.fileName, (int)this.useCommonFolder, mode, elapsed));

        return true;
    }

    /** データベースファイル名。 */
    string fileName;

    /** 共有フォルダ使用有無。 */
    bool useCommonFolder;

    /** データベースハンドル。 */
    int databaseHandle;

    /** ロガー。 */
    Logger logger;
};

#endif // MSTNG_DATABASE_SQLITE_DATABASE_MQH
