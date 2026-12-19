//+------------------------------------------------------------------+
//|                                   ObservationDatabaseSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_DATABASE_SESSION_MQH
#define MSTNG_ZZE_OBSERVATION_DATABASE_SESSION_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Database\ZigZagElliotM5ObservationDatabaseContext.mqh>
#include <Mstng\Database\ZigZagElliotObservationWriterLock.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 観測DBの接続、Runの再利用、実行元の検証、Writerの排他を管理する。
 */
class ObservationDatabaseSession {
public:
    /** 別用途DBまたは実行元変更を検出し収集を停止した場合true。 */
    bool databaseRejected;

    /** 観測を保存可能なDB接続がある場合true。 */
    bool databaseReady;

    /** Writer排他ハンドルを取得できず収集を停止した場合true。 */
    bool competingWriterDetected;

    /** 全観測に紐付ける単一Run。 */
    ZigZagElliotAlertRunEntity databaseRun;

    /** DB Contextが所有する観測永続化Serviceへの非所有参照。 */
    ZigZagElliotObservationPersistenceService
        *observationPersistenceService;

    /** 次にDB接続または保存を再試行できるローカル時刻。 */
    datetime nextDatabaseRetryTime;

    /** DB状態の表示用メッセージ。 */
    string lastDatabaseMessage;

    /**
     * 初期化の途中で破棄されても安全な未接続状態にする。
     */
    ObservationDatabaseSession() {
        this.databaseContext = NULL;
        this.m5DatabaseContext = NULL;
        this.observationPersistenceService = NULL;
        this.reset();
    }

    /**
     * Controllerが所有するRun中の設定と通貨状態を参照する。
     */
    void configure(
        ObservationRunSettings &fromSettings,
        ZigZagElliotObservationProfile &fromProfile,
        ObservationSymbolState &fromSymbols,
        Logger &fromLogger
    ) {
        this.settings = GetPointer(fromSettings);
        this.observationProfile = GetPointer(fromProfile);
        this.symbols = GetPointer(fromSymbols);
        this.logger = GetPointer(fromLogger);
    }

    /**
     * DBとWriter排他を解放し、次の初期化に備える。
     */
    void close() {
        this.releaseDatabase(false);
        this.writerLock.release();
        this.reset();
    }

    /**
     * @return DBの再接続中も継続して排他を保持している場合true。
     */
    bool isWriterActive() {
        return this.writerLock.isHeld() && !this.competingWriterDetected && !this.databaseRejected;
    }

    /**
     * 通常観測の生成前に、未取得のRun実行元を補う。事前分析では呼ばない。
     */
    bool prepareCaptureSource(const int fromIndex) {
        if (this.databaseRun.sourceServer == "") {
            this.databaseRun.sourceServer = AccountInfoString(ACCOUNT_SERVER);
            if (this.observationProfile.isM5()) {
                this.databaseRun.sourceLogin = (long)AccountInfoInteger(ACCOUNT_LOGIN);
            }

            if (this.databaseRun.sourceServer == "") {
                this.symbols.symbolRetryCounts[fromIndex]++;
                this.symbols.setSymbolStatus(
                    fromIndex,
                    "RETRY",
                    "取引サーバー情報を取得待ち"
                );

                return false;
            }
        }

        return true;
    }

    /**
     * M5の収集前・保存前に実行元を確認し、別口座の値を同じRunへ混在させない。
     *
     * @return H1、または固定したM5実行元が現在と一致する場合true。
     */
    bool ensureExecutionSource() {
        if (!this.observationProfile.isM5()) {
            return true;
        }

        string sourceServer = AccountInfoString(ACCOUNT_SERVER);
        long sourceLogin = (long)AccountInfoInteger(ACCOUNT_LOGIN);
        if (sourceServer == "") {
            this.lastDatabaseMessage = "取引サーバー情報を取得待ち";

            return false;
        }

        if (this.databaseRun.sourceServer == "") {
            this.databaseRun.sourceServer = sourceServer;
            this.databaseRun.sourceLogin = sourceLogin;

            return true;
        }

        if (this.databaseRun.sourceServer != sourceServer
                || this.databaseRun.sourceLogin != sourceLogin) {
            this.databaseRejected = true;
            this.lastDatabaseMessage = "実行元口座の変更を検出。収集を停止しました";
            this.releaseDatabase(false);
            for (int i = 0; i < ArraySize(this.symbols.symbolNames); i++) {
                this.symbols.setSymbolStatus(i, "ERR", this.lastDatabaseMessage);
            }

            return false;
        }

        if (this.lastDatabaseMessage == "取引サーバー情報を取得待ち") {
            this.lastDatabaseMessage = "";
        }

        return true;
    }

    /**
     * DB接続とは独立して、稼働中Writerの排他ハンドルを確保する。
     *
     * 取得失敗時は収集を停止する。既存SnapshotのRun番号は競合判定に使わない。
     *
     * @return このインスタンスが排他ハンドルを保持している場合true。
     */
    bool ensureWriterLock() {
        if (this.writerLock.isHeld()) {
            return true;
        }

        ResetLastError();
        if (this.writerLock.acquire(
                this.settings.databaseFileName,
                this.settings.databaseUseCommonFolder,
                this.databaseRun.sourceMode,
                ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5())
            )) {
            return true;
        }

        int errorCode = GetLastError();
        this.competingWriterDetected = true;
        this.lastDatabaseMessage =
            "Writerロック取得失敗（別Writer稼働またはファイルアクセス不可）";

        for (int i = 0; i < ArraySize(this.symbols.symbolNames); i++) {
            this.symbols.setSymbolStatus(i, "ERR", this.lastDatabaseMessage);
        }

        this.logger.error(__FUNCTION__, StringFormat(
            "Observation writer lock unavailable. database=%s common=%d mode=%s anchor=%s error=%d",
            this.settings.databaseFileName,
            (int)this.settings.databaseUseCommonFolder,
            this.databaseRun.sourceMode,
            ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5()),
            errorCode
        ));

        return false;
    }

    /**
     * 再試行時刻に達している場合、DB接続と同一Runを再準備する。
     */
    void tryReconnectDatabaseIfDue() {
        if (this.databaseReady || this.databaseRejected) {
            return;
        }

        datetime localTime = TimeLocal();

        if (this.nextDatabaseRetryTime > localTime) {
            return;
        }

        if (!this.tryInitializeDatabase()) {
            this.nextDatabaseRetryTime =
                localTime + this.settings.databaseRetrySeconds;
        }
    }

    /**
     * DB関連リソースを解放する。
     *
     * @param fromClearRun Run情報も初期化する場合true
     */
    void releaseDatabase(const bool fromClearRun) {
        this.databaseReady = false;
        this.observationPersistenceService = NULL;

        if (this.databaseContext != NULL) {
            this.databaseContext.close();
            delete this.databaseContext;
            this.databaseContext = NULL;
        }

        if (this.m5DatabaseContext != NULL) {
            this.m5DatabaseContext.close();
            delete this.m5DatabaseContext;
            this.m5DatabaseContext = NULL;
        }

        if (fromClearRun) {
            ZeroMemory(this.databaseRun);
        }
    }

private:
    /** 単一SQLite接続と永続化Serviceの所有者。 */
    ZigZagElliotAlertDatabaseContext *databaseContext;

    /** M5専用の用途検査付きDB接続。H1では生成しない。 */
    ZigZagElliotM5ObservationDatabaseContext *m5DatabaseContext;

    /** 稼働中の観測WriterをDB・モード・基準足ごとに排他制御する。 */
    ZigZagElliotObservationWriterLock writerLock;

    /** 観測DBの起動設定。非所有。 */
    ObservationRunSettings *settings;

    /** 起動時固定の観測基準足。非所有。 */
    ZigZagElliotObservationProfile *observationProfile;

    /** 停止理由を反映する通貨別状態。非所有。 */
    ObservationSymbolState *symbols;

    /** Controllerと共有するログ出力先。非所有。 */
    Logger *logger;

    /**
     * 接続の使用を終了したRunの状態と非所有参照をクリアする。
     */
    void reset() {
        this.settings = NULL;
        this.observationProfile = NULL;
        this.symbols = NULL;
        this.logger = NULL;
        this.databaseReady = false;
        this.competingWriterDetected = false;
        this.databaseRejected = false;
        this.nextDatabaseRetryTime = 0;
        this.lastDatabaseMessage = "";
        ZeroMemory(this.databaseRun);
    }

    /**
     * SQLite接続、観測Serviceおよび単一Runを準備する。
     *
     * @return 観測を保存可能になった場合true
     */
    bool tryInitializeDatabase() {
        this.releaseDatabase(false);

        if (this.observationProfile.isM5()) {
            return this.tryInitializeM5Database();
        }

        this.databaseRun.sourceServer =
            AccountInfoString(ACCOUNT_SERVER);
        this.databaseRun.sourceLogin =
            (long)AccountInfoInteger(ACCOUNT_LOGIN);

        if (this.databaseRun.sourceServer == "") {
            this.lastDatabaseMessage = "取引サーバー接続を待機中";

            return false;
        }

        this.databaseContext = new ZigZagElliotAlertDatabaseContext(
            this.settings.databaseFileName,
            this.settings.databaseUseCommonFolder,
            true
        );

        if (this.databaseContext == NULL
                || !this.databaseContext.open()) {
            this.lastDatabaseMessage = "DB接続を再試行中";
            this.releaseDatabase(false);

            return false;
        }

        ZigZagElliotAlertPersistenceService *alertPersistenceService =
            this.databaseContext.getPersistenceService();
        this.observationPersistenceService =
            this.databaseContext.getObservationPersistenceService();

        if (alertPersistenceService == NULL
                || this.observationPersistenceService == NULL
                || !alertPersistenceService.saveRun(this.databaseRun)) {
            this.lastDatabaseMessage = "DB Run保存を再試行中";
            this.releaseDatabase(false);

            return false;
        }

        this.databaseReady = true;
        this.nextDatabaseRetryTime = 0;
        this.lastDatabaseMessage = "";
        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "H1 observation database is ready. runId=%I64d runUid=%s",
                this.databaseRun.id,
                this.databaseRun.runUid
            )
        );

        return true;
    }

    /**
     * M5用途検査付きDBと同じRunを再準備する。
     *
     * @return 保存可能な接続を準備できた場合true。
     */
    bool tryInitializeM5Database() {
        if (!this.ensureExecutionSource()) {
            return false;
        }

        this.m5DatabaseContext = new ZigZagElliotM5ObservationDatabaseContext(
            this.settings.databaseFileName, this.settings.databaseUseCommonFolder
        );
        if (this.m5DatabaseContext == NULL || !this.m5DatabaseContext.open()) {
            if (this.m5DatabaseContext != NULL
                    && this.m5DatabaseContext.isDatabaseRejected()) {
                this.databaseRejected = true;
                this.lastDatabaseMessage = "別用途・未対応DBのため収集を停止。M5専用DBを指定してください";
                for (int i = 0; i < ArraySize(this.symbols.symbolNames); i++) {
                    this.symbols.setSymbolStatus(i, "ERR", this.lastDatabaseMessage);
                }
            } else {
                this.lastDatabaseMessage = "DB接続を再試行中";
            }
            this.releaseDatabase(false);

            return false;
        }

        this.observationPersistenceService = this.m5DatabaseContext.getPersistenceService();
        if (this.observationPersistenceService == NULL
                || !this.m5DatabaseContext.saveRun(this.databaseRun)) {
            this.lastDatabaseMessage = "DB Run保存を再試行中";
            this.releaseDatabase(false);

            return false;
        }

        this.databaseReady = true;
        this.nextDatabaseRetryTime = 0;
        this.lastDatabaseMessage = "";
        this.logger.info(__FUNCTION__, StringFormat(
            "M5 observation database is ready. runId=%I64d runUid=%s",
            this.databaseRun.id, this.databaseRun.runUid
        ));

        return true;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_DATABASE_SESSION_MQH
